# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::PaystackSignature do
  let(:body) { '{"event":"charge.success","data":{"amount":500000}}' }
  let(:timestamp) { 1_800_000_000 }
  let(:now) { Time.zone.at(timestamp) }
  let(:webhook_secret) { 'whsec_test_signing_secret' }

  def signature(secret, payload)
    OpenSSL::HMAC.hexdigest('SHA512', secret, payload)
  end

  describe '.valid?' do
    it 'accepts the timestamped Paystack-Signature using the exact raw body' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{digest}" }

      expect(valid_signature(headers: headers, secret: webhook_secret)).to be(true)
    end

    it 'accepts any valid v1 signature during signing-secret rotation' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_old:#{'0' * 128},v1=whk_new:#{digest}" }

      expect(valid_signature(headers: headers, secret: webhook_secret)).to be(true)
    end

    it 'rejects timestamps outside the five-minute window' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{digest}" }

      expect(valid_signature(headers: headers, secret: webhook_secret, time: now + 301.seconds)).to be(false)
    end

    it 'rejects a modified raw body' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{digest}" }

      expect(valid_signature(headers: headers, secret: webhook_secret, payload: body.sub('success', 'failed')))
        .to be(false)
    end

    it 'rejects malformed and missing signatures' do
      malformed = { 'Paystack-Signature' => 't=invalid,v1=broken' }

      expect(valid_signature(headers: malformed, secret: webhook_secret)).to be(false)
      expect(valid_signature(headers: {}, secret: webhook_secret)).to be(false)
    end

    it 'supports the legacy X-Paystack-Signature while migrating to signing secrets' do
      secret_key = 'sk_test_legacy_secret'
      headers = { 'X-Paystack-Signature' => signature(secret_key, body) }

      expect(valid_signature(headers: headers, secret_key: secret_key)).to be(true)
    end

    it 'does not use the legacy signature when a modern header is present without its signing secret' do
      secret_key = 'sk_test_legacy_secret'
      legacy_digest = signature(secret_key, body)
      headers = {
        'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{'0' * 128}",
        'X-Paystack-Signature' => legacy_digest
      }

      expect(valid_signature(headers: headers, secret_key: secret_key)).to be(false)
    end

    it 'does not fall back to the legacy header when a modern signature is present but invalid' do
      secret_key = 'sk_test_legacy_secret'
      legacy_digest = signature(secret_key, body)
      headers = {
        'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{'0' * 128}",
        'X-Paystack-Signature' => legacy_digest
      }

      expect(valid_signature(headers: headers, secret: webhook_secret, secret_key: secret_key)).to be(false)
    end
  end

  def valid_signature(headers:, secret: nil, secret_key: nil, payload: body, time: now)
    described_class.valid?(
      raw_body: payload,
      headers: headers,
      webhook_secret: secret,
      secret_key: secret_key,
      now: time
    )
  end
end
