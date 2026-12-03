# frozen_string_literal: true

class CandyAI::ProcessPaystackEventJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    event = CandyAI::PaystackEvent.find(event_id)
    return unless claim_event(event)

    dispatch_event(event)
    event.update!(status: 'processed', processed_at: Time.current, last_error: nil)
  rescue StandardError => e
    event&.update(status: 'failed', last_error: "#{e.class}: #{e.message}".first(500))
    raise
  end

  private

  def claim_event(event)
    event.with_lock do
      next false if event.status == 'processed'
      next false if recently_processing?(event)

      event.update!(status: 'processing', attempts: event.attempts + 1)
      true
    end
  end

  def recently_processing?(event)
    event.status == 'processing' && event.updated_at > 5.minutes.ago
  end

  def dispatch_event(event)
    case event.event_type
    when 'charge.success' then process_success(event)
    when 'charge.failed' then process_failure(event)
    end
  end

  def process_success(event)
    transaction = CandyAI::PaystackTransaction.find_by(reference: event.reference)
    return unless transaction

    client = CandyAI::PaystackClient.new
    verified = client.verify_transaction(transaction.reference)
    validate_verified_transaction!(verified, client)
    result = CandyAI::SettlePaystackInvoice.call(transaction: transaction, verified: verified)
    Rails.logger.warn("CandyAI Paystack payment requires review: #{transaction.reference}") if result[:requires_review]
  end

  def validate_verified_transaction!(verified, client)
    raise CandyAI::PaystackClient::Error, 'Paystack verification did not confirm success' unless verified['status'] == 'success'

    expected_domain = client.test_mode? ? 'test' : 'live'
    return if verified['domain'] == expected_domain

    raise CandyAI::PaystackClient::Error, 'Paystack transaction environment mismatch'
  end

  def process_failure(event)
    transaction = CandyAI::PaystackTransaction.find_by(reference: event.reference)
    return unless transaction

    transaction.with_lock do
      update_failed_transaction(transaction, event)
    end
  end

  def update_failed_transaction(transaction, event)
    return unless transaction.status.in?(%w[initializing pending])

    transaction.update!(
      status: 'failed',
      failure_reason: event.payload.dig('data', 'gateway_response').to_s.first(300)
    )
  end
end
