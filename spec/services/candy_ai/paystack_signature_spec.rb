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

      valid = described_class.valid?(raw_body: body, headers: headers, webhook_secret: webhook_secret, now: now)
      expect(valid).to be(true)
    end

    it 'accepts any valid v1 signature during signing-secret rotation' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_old:#{'0' * 128},v1=whk_new:#{digest}" }

      valid = described_class.valid?(raw_body: body, headers: headers, webhook_secret: webhook_secret, now: now)
      expect(valid).to be(true)
    end

    it 'rejects timestamps outside the five-minute window' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{digest}" }

      expect(described_class.valid?(
              raw_body: body, headers: headers, webhook_secret: webhook_secret, now: now + 301.seconds
      )).to be(false)
    end

    it 'rejects a modified raw body' do
      digest = signature(webhook_secret, "#{timestamp}.#{body}")
      headers = { 'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{digest}" }

      expect(described_class.valid?(
          raw_body: body.sub('success', 'failed'), headers: headers, webhook_secret: webhook_secret, now: now
      )).to be(false)
    end

    it 'rejects malformed and missing signatures' do
      expect(described_class.valid?(
          raw_body: body, headers: { 'Paystack-Signature' => 't=invalid,v1=broken' },
          webhook_secret: webhook_secret, now: now
      )).to be(false)
      expect(described_class.valid?(raw_body: body, headers: {}, webhook_secret: webhook_secret, now: now)).to be(false)
    end

    it 'supports the legacy X-Paystack-Signature while migrating to signing secrets' do
      secret_key = 'sk_test_legacy_secret'
      digest = signature(secret_key, body)
      headers = { 'X-Paystack-Signature' => digest }

      expect(described_class.valid?(raw_body: body, headers: headers, secret_key: secret_key, now: now)).to be(true)
    end

    it 'does not use the legacy signature when a modern header is present without its signing secret' do
      secret_key = 'sk_test_legacy_secret'
      legacy_digest = signature(secret_key, body)
      headers = {
        'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{'0' * 128}",
        'X-Paystack-Signature' => legacy_digest
      }

      expect(described_class.valid?(
        raw_body: body, headers: headers, secret_key: secret_key, now: now
      )).to be(false)
    end

    it 'does not fall back to the legacy header when a modern signature is present but invalid' do
      secret_key = 'sk_test_legacy_secret'
      legacy_digest = signature(secret_key, body)
      headers = {
        'Paystack-Signature' => "t=#{timestamp},v1=whk_test:#{'0' * 128}",
        'X-Paystack-Signature' => legacy_digest
      }

      expect(described_class.valid?(
        raw_body: body, headers: headers, webhook_secret: webhook_secret, secret_key: secret_key, now: now
      )).to be(false)
    end
  end
end
