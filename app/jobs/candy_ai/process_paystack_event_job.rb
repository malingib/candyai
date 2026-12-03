# frozen_string_literal: true

class CandyAI::ProcessPaystackEventJob < ApplicationJob
  queue_as :default

  def perform(event_id)
    event = CandyAI::PaystackEvent.find(event_id)
    should_process = event.with_lock do
      next false if event.status == 'processed'
      next false if event.status == 'processing' && event.updated_at > 5.minutes.ago

      event.update!(status: 'processing', attempts: event.attempts + 1)
      true
    end
    return unless should_process

    case event.event_type
    when 'charge.success'
      process_success(event)
    when 'charge.failed'
      process_failure(event)
    end

    event.update!(status: 'processed', processed_at: Time.current, last_error: nil)
  rescue StandardError => e
    event&.update(status: 'failed', last_error: "#{e.class}: #{e.message}".first(500))
    raise
  end

  private

  def process_success(event)
    transaction = CandyAI::PaystackTransaction.find_by(reference: event.reference)
    return unless transaction

    client = CandyAI::PaystackClient.new
    verified = client.verify_transaction(transaction.reference)
    unless verified['status'] == 'success'
      raise CandyAI::PaystackClient::Error, 'Paystack verification did not confirm success'
    end

    expected_domain = client.test_mode? ? 'test' : 'live'
    unless verified['domain'] == expected_domain
      raise CandyAI::PaystackClient::Error, 'Paystack transaction environment mismatch'
    end

    result = CandyAI::SettlePaystackInvoice.call(transaction: transaction, verified: verified)
    Rails.logger.warn("CandyAI Paystack payment requires review: #{transaction.reference}") if result[:requires_review]
  end

  def process_failure(event)
    transaction = CandyAI::PaystackTransaction.find_by(reference: event.reference)
    return unless transaction

    transaction.with_lock do
      transaction.update!(
        status: 'failed',
        failure_reason: event.payload.dig('data', 'gateway_response').to_s.first(300)
      ) if transaction.status.in?(%w[initializing pending])
    end
  end
end
