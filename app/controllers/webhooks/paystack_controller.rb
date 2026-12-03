# frozen_string_literal: true

require 'digest'
require 'json'

class Webhooks::PaystackController < ActionController::API
  MAX_BODY_BYTES = 256.kilobytes

  def receive
    secret_key = ENV['PAYSTACK_SECRET_KEY'].to_s
    webhook_secret = ENV['PAYSTACK_WEBHOOK_SECRET'].to_s
    return head :service_unavailable if secret_key.blank?

    raw_body = request.body.read
    return head :bad_request if raw_body.blank? || raw_body.bytesize > MAX_BODY_BYTES

    valid = CandyAI::PaystackSignature.valid?(
      raw_body: raw_body,
      headers: request.headers,
      webhook_secret: webhook_secret,
      secret_key: secret_key
    )
    return head :unauthorized unless valid

    payload = JSON.parse(raw_body)
    event_type = payload['event'].to_s
    return head :bad_request if event_type.blank? || payload['data'].is_a?(Hash) == false

    reference = payload.dig('data', 'reference').to_s.presence
    event_key = Digest::SHA256.hexdigest(raw_body)
    event = CandyAI::PaystackEvent.create_or_find_by!(event_key: event_key) do |record|
      record.event_type = event_type.first(100)
      record.reference = reference
      record.payload = {
        'event' => event_type,
        'data' => {
          'reference' => reference,
          'gateway_response' => payload.dig('data', 'gateway_response').to_s.first(300)
        }
      }
      record.signature_verified_at = Time.current
    end

    CandyAI::ProcessPaystackEventJob.perform_later(event.id) unless event.status == 'processed'
    head :ok
  rescue JSON::ParserError
    head :bad_request
  rescue ActiveRecord::RecordNotUnique
    head :ok
  end
end
