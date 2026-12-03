# frozen_string_literal: true

require 'openssl'

class CandyAI::PaystackSignature
  MAX_CLOCK_SKEW_SECONDS = 300
  HEX_SHA512_PATTERN = /\A[0-9a-f]{128}\z/i

  def self.valid?(raw_body:, headers:, webhook_secret: nil, secret_key: nil, now: Time.current)
    modern_header = header_value(headers, 'Paystack-Signature')
    return verify_timestamped(raw_body, modern_header, webhook_secret, now) if modern_header.present? && webhook_secret.present?
    return false if modern_header.present?

    valid_legacy_signature?(raw_body, headers, secret_key)
  end

  def self.valid_legacy_signature?(raw_body, headers, secret_key)
    legacy_header = header_value(headers, 'X-Paystack-Signature')
    return false if legacy_header.blank? || secret_key.blank? || !HEX_SHA512_PATTERN.match?(legacy_header)

    secure_compare(OpenSSL::HMAC.hexdigest('SHA512', secret_key, raw_body), legacy_header.downcase)
  end
  private_class_method :valid_legacy_signature?

  def self.verify_timestamped(raw_body, header, secret, now)
    timestamp, signatures = parse_signature_header(header)
    return false unless timestamp && signatures.any?
    return false unless timestamp_fresh?(timestamp, now)

    expected = OpenSSL::HMAC.hexdigest('SHA512', secret, "#{timestamp}.#{raw_body}")
    signatures.any? { |signature| valid_digest?(expected, signature) }
  end
  private_class_method :verify_timestamped

  def self.parse_signature_header(header)
    fields = header.split(',').map(&:strip)
    timestamp = fields.find { |field| field.start_with?('t=') }&.delete_prefix('t=')
    [Integer(timestamp, 10), signature_values(fields)]
  rescue ArgumentError, TypeError
    [nil, []]
  end
  private_class_method :parse_signature_header

  def self.timestamp_fresh?(timestamp, now)
    (now.to_i - timestamp).abs <= MAX_CLOCK_SKEW_SECONDS
  end
  private_class_method :timestamp_fresh?

  def self.signature_values(fields)
    fields.filter_map do |field|
      next unless field.start_with?('v1=')

      parts = field.delete_prefix('v1=').split(':', 2)
      parts.last if parts.length == 2
    end
  end
  private_class_method :signature_values

  def self.valid_digest?(expected, signature)
    HEX_SHA512_PATTERN.match?(signature) && secure_compare(expected, signature.downcase)
  end
  private_class_method :valid_digest?

  def self.header_value(headers, name)
    headers[name] || headers[name.downcase] || headers[name.upcase]
  end
  private_class_method :header_value

  def self.secure_compare(expected, actual)
    ActiveSupport::SecurityUtils.secure_compare(expected, actual)
  end
  private_class_method :secure_compare
end
