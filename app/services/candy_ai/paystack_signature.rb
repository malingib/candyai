# frozen_string_literal: true

require 'openssl'

class CandyAI::PaystackSignature
  MAX_CLOCK_SKEW_SECONDS = 300
  HEX_SHA512_PATTERN = /\A[0-9a-f]{128}\z/i

  def self.valid?(raw_body:, headers:, webhook_secret: nil, secret_key: nil, now: Time.current)
    modern_header = header_value(headers, 'Paystack-Signature')
    if modern_header.present?
      return false if webhook_secret.blank?

      return verify_timestamped(raw_body, modern_header, webhook_secret, now)
    end

    # Transitional support for Paystack's deprecated signature header.
    legacy_header = header_value(headers, 'X-Paystack-Signature')
    return false if legacy_header.blank? || secret_key.blank? || !HEX_SHA512_PATTERN.match?(legacy_header)

    secure_compare(OpenSSL::HMAC.hexdigest('SHA512', secret_key, raw_body), legacy_header.downcase)
  end

  def self.verify_timestamped(raw_body, header, secret, now)
    fields = header.split(',').map(&:strip)
    timestamp = fields.find { |field| field.start_with?('t=') }&.delete_prefix('t=')
    signatures = fields.filter_map do |field|
      next unless field.start_with?('v1=')

      parts = field.delete_prefix('v1=').split(':', 2)
      parts.last if parts.length == 2
    end

    signed_at = Integer(timestamp, 10)
    return false if (now.to_i - signed_at).abs > MAX_CLOCK_SKEW_SECONDS
    return false if signatures.empty?

    expected = OpenSSL::HMAC.hexdigest('SHA512', secret, "#{timestamp}.#{raw_body}")
    signatures.any? do |signature|
      HEX_SHA512_PATTERN.match?(signature) && secure_compare(expected, signature.downcase)
    end
  rescue ArgumentError, TypeError
    false
  end
  private_class_method :verify_timestamped

  def self.header_value(headers, name)
    headers[name] || headers[name.downcase] || headers[name.upcase]
  end
  private_class_method :header_value

  def self.secure_compare(expected, actual)
    ActiveSupport::SecurityUtils.secure_compare(expected, actual)
  end
  private_class_method :secure_compare
end
