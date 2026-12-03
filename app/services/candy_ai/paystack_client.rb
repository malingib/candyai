# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'
require 'openssl'

class CandyAI::PaystackClient
  API_BASE = 'https://api.paystack.co'
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 15
  CURRENCIES = %w[KES USD].freeze

  class Error < StandardError; end

  def initialize(secret_key: ENV.fetch('PAYSTACK_SECRET_KEY', nil))
    @secret_key = secret_key.to_s
    valid_key = @secret_key.match?(/\Ask_(test|live)_[A-Za-z0-9_-]+\z/)
    raise Error, 'Paystack is not configured' unless valid_key
    raise Error, 'Paystack live mode is disabled' if live_key? && ENV['PAYSTACK_LIVE_MODE_ENABLED'] != 'true'
  end

  def initialize_transaction(details = nil, **options)
    details ||= options
    validate_transaction!(details)
    payload = transaction_payload(details)
    response = request(Net::HTTP::Post, '/transaction/initialize', payload)
    data = response.fetch('data', {})
    raise Error, 'Paystack did not return a checkout URL' if data['authorization_url'].blank?

    data
  end

  def test_mode?
    @secret_key.start_with?('sk_test_')
  end

  def live_key?
    @secret_key.start_with?('sk_live_')
  end

  def verify_transaction(reference)
    validate_reference!(reference)
    request(Net::HTTP::Get, "/transaction/verify/#{URI.encode_www_form_component(reference)}")
      .fetch('data', {})
  end

  private

  def validate_transaction!(details)
    validate_email!(details[:email])
    validate_amount!(details[:amount_minor])
    validate_currency!(details[:currency])
    validate_reference!(details[:reference])
    validate_metadata!(details[:metadata] || {})
  end

  def validate_email!(email)
    return if email.to_s.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)

    raise Error, 'A valid customer email is required'
  end

  def validate_amount!(amount)
    return if amount.is_a?(Integer) && amount.positive?

    raise Error, 'Amount must be a positive integer in minor units'
  end

  def validate_currency!(currency)
    return if CURRENCIES.include?(currency.to_s.upcase)

    raise Error, 'Unsupported billing currency'
  end

  def validate_reference!(reference)
    return if reference.to_s.match?(/\A[A-Za-z0-9.=-]{1,100}\z/)

    raise Error, 'Invalid Paystack reference'
  end

  def validate_metadata!(metadata)
    raise Error, 'Metadata must be an object' unless metadata.is_a?(Hash)
    raise Error, 'Metadata is too large' if metadata.to_json.bytesize > 16.kilobytes
  end

  def transaction_payload(details)
    payload = {
      email: details[:email].to_s.strip.downcase,
      amount: details[:amount_minor],
      currency: details[:currency].to_s.upcase,
      reference: details[:reference],
      metadata: details[:metadata] || {}
    }
    add_callback_url(payload, details[:callback_url])
    payload
  end

  def add_callback_url(payload, callback_url)
    return if callback_url.blank?

    callback_uri = URI.parse(callback_url)
    valid = callback_uri.is_a?(URI::HTTPS) && callback_uri.host.present? && callback_uri.userinfo.nil?
    raise Error, 'Paystack callback URL must be a valid HTTPS URL' unless valid

    payload[:callback_url] = callback_uri.to_s
  end

  def request(http_method, path, payload = nil)
    uri = URI.join(API_BASE, path)
    http_request = build_request(http_method, uri, payload)
    response = perform_request(uri, http_request)
    parse_response(response)
  rescue JSON::ParserError
    raise Error, 'Paystack returned an invalid response'
  rescue Net::OpenTimeout, Net::ReadTimeout
    raise Error, 'Paystack request timed out'
  rescue SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError
    raise Error, 'Paystack is temporarily unavailable'
  end

  def build_request(http_method, uri, payload)
    http_request = http_method.new(uri)
    http_request['Authorization'] = "Bearer #{@secret_key}"
    http_request['Content-Type'] = 'application/json'
    http_request.body = payload.to_json if payload
    http_request
  end

  def perform_request(uri, http_request)
    Net::HTTP.start(
      uri.host, uri.port,
      use_ssl: true,
      open_timeout: OPEN_TIMEOUT,
      read_timeout: READ_TIMEOUT
    ) { |http| http.request(http_request) }
  end

  def parse_response(response)
    parsed = JSON.parse(response.body)
    return parsed if response.is_a?(Net::HTTPSuccess) && parsed['status'] == true

    message = parsed['message'].presence || 'Paystack request failed'
    raise Error, message.to_s.first(300)
  end
end
