# frozen_string_literal: true

require 'digest'
require 'json'

class Webhooks::PaystackController < ActionController::API
  MAX_BODY_BYTES = 256.kilobytes

  def receive
    return head :service_unavailable unless paystack_configured?

    raw_body = request.body.read
    return head :bad_request unless valid_body?(raw_body)
    return head :unauthorized unless valid_signature?(raw_body)

    event = persist_event(parse_payload(raw_body), raw_body)
    enqueue_event(event)
    head :ok
  rescue JSON::ParserError
    head :bad_request
  rescue ActiveRecord::RecordNotUnique
    head :ok
  end

  private

  def paystack_configured?
    ENV['PAYSTACK_SECRET_KEY'].present?
  end

  def valid_body?(raw_body)
    raw_body.present? && raw_body.bytesize <= MAX_BODY_BYTES
  end

  def valid_signature?(raw_body)
    CandyAI::PaystackSignature.valid?(
      raw_body: raw_body,
      headers: request.headers,
      webhook_secret: ENV['PAYSTACK_WEBHOOK_SECRET'].to_s,
      secret_key: ENV['PAYSTACK_SECRET_KEY'].to_s
    )
  end

  def parse_payload(raw_body)
    payload = JSON.parse(raw_body)
    valid_event = payload['event'].present? && payload['data'].is_a?(Hash)
    raise JSON::ParserError, 'Invalid Paystack event payload' unless valid_event

    payload
  end

  def persist_event(payload, raw_body)
    reference = payload.dig('data', 'reference').to_s.presence
    CandyAI::PaystackEvent.create_or_find_by!(event_key: Digest::SHA256.hexdigest(raw_body)) do |record|
      record.event_type = payload['event'].first(100)
      record.reference = reference
      record.payload = minimal_payload(payload, reference)
      record.signature_verified_at = Time.current
    end
  end

  def minimal_payload(payload, reference)
    {
      'event' => payload['event'],
      'data' => {
        'reference' => reference,
        'gateway_response' => payload.dig('data', 'gateway_response').to_s.first(300)
      }
    }
  end

  def enqueue_event(event)
    CandyAI::ProcessPaystackEventJob.perform_later(event.id) unless event.status == 'processed'
  end
end
