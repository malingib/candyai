# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'
require 'openssl'

class CandyAI::PaystackClient
  API_BASE = 'https://api.paystack.co'.freeze
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 15
  CURRENCIES = %w[KES USD].freeze

  class Error < StandardError; end

  def initialize(secret_key: ENV['PAYSTACK_SECRET_KEY'])
    @secret_key = secret_key.to_s
    raise Error, 'Paystack is not configured' unless @secret_key.match?(/\Ask_(test|live)_[A-Za-z0-9_-]+\z/)
  end

  def initialize_transaction(email:, amount_minor:, currency:, reference:, callback_url: nil, metadata: {})
    validate_transaction!(email, amount_minor, currency, reference, metadata)

    payload = {
      email: email.to_s.strip.downcase,
      amount: amount_minor,
      currency: currency.to_s.upcase,
      reference: reference,
      metadata: metadata
    }
    if callback_url.present?
      callback_uri = URI.parse(callback_url)
      valid_callback = callback_uri.is_a?(URI::HTTPS) && callback_uri.host.present? && callback_uri.userinfo.nil?
      raise Error, 'Paystack callback URL must be a valid HTTPS URL' unless valid_callback

      payload[:callback_url] = callback_uri.to_s
    end

    response = request(Net::HTTP::Post, '/transaction/initialize', payload)
    data = response.fetch('data', {})
    raise Error, 'Paystack did not return a checkout URL' if data['authorization_url'].blank?

    data
  end

  def test_mode?
    @secret_key.start_with?('sk_test_')
  end

  def verify_transaction(reference)
    raise Error, 'Invalid Paystack reference' unless reference.to_s.match?(/\A[A-Za-z0-9.=-]{1,100}\z/)

    request(Net::HTTP::Get, "/transaction/verify/#{URI.encode_www_form_component(reference)}")
      .fetch('data', {})
  end

  private

  def validate_transaction!(email, amount_minor, currency, reference, metadata)
    raise Error, 'A valid customer email is required' unless email.to_s.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
    valid_amount = amount_minor.is_a?(Integer) && amount_minor.positive?
    raise Error, 'Amount must be a positive integer in minor units' unless valid_amount
    raise Error, 'Unsupported billing currency' unless CURRENCIES.include?(currency.to_s.upcase)
    raise Error, 'Invalid Paystack reference' unless reference.to_s.match?(/\A[A-Za-z0-9.=-]{1,100}\z/)
    raise Error, 'Metadata must be an object' unless metadata.is_a?(Hash)
    raise Error, 'Metadata is too large' if metadata.to_json.bytesize > 16.kilobytes
  end

  def request(http_method, path, payload = nil)
    uri = URI.join(API_BASE, path)
    http_request = http_method.new(uri)
    http_request['Authorization'] = "Bearer #{@secret_key}"
    http_request['Content-Type'] = 'application/json'
    http_request.body = payload.to_json if payload

    response = Net::HTTP.start(
      uri.host, uri.port,
      use_ssl: true,
      open_timeout: OPEN_TIMEOUT,
      read_timeout: READ_TIMEOUT
    ) { |http| http.request(http_request) }

    parsed = JSON.parse(response.body)
    unless response.is_a?(Net::HTTPSuccess) && parsed['status'] == true
      message = parsed['message'].presence || 'Paystack request failed'
      raise Error, message.to_s.first(300)
    end

    parsed
  rescue JSON::ParserError
    raise Error, 'Paystack returned an invalid response'
  rescue Net::OpenTimeout, Net::ReadTimeout
    raise Error, 'Paystack request timed out'
  rescue SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError
    raise Error, 'Paystack is temporarily unavailable'
  end
end
