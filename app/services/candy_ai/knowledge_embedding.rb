# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'

# Generates vectors through the same OpenAI-compatible endpoint configured for
# CandyAI chat. Providers without an embeddings endpoint safely use lexical RAG.
class CandyAI::KnowledgeEmbedding
  DEFAULT_MODEL = 'text-embedding-3-small'
  DIMENSIONS = 1536
  OPEN_TIMEOUT_SECONDS = 8
  READ_TIMEOUT_SECONDS = 25

  def self.generate(text)
    return if text.blank?

    api_key = ENV['CANDYAI_AI_API_KEY'].presence
    return unless api_key

    model = ENV['CANDYAI_EMBEDDING_MODEL'].presence || ENV.fetch('CANDY_AI_EMBEDDING_MODEL', DEFAULT_MODEL)
    payload = request_embedding(text, api_key, model)
    normalize_embedding(payload, model)
  rescue StandardError => e
    Rails.logger.warn("[CandyAI] Embedding generation unavailable (#{e.class.name})")
    nil
  end

  def self.request_embedding(text, api_key, model)
    uri = embeddings_uri
    request = Net::HTTP::Post.new(uri)
    request['Authorization'] = "Bearer #{api_key}"
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(model: model, input: text.to_s)

    response = Net::HTTP.start(
      uri.host,
      uri.port,
      use_ssl: uri.scheme == 'https',
      open_timeout: OPEN_TIMEOUT_SECONDS,
      read_timeout: READ_TIMEOUT_SECONDS
    ) { |http| http.request(request) }

    unless response.is_a?(Net::HTTPSuccess)
      Rails.logger.warn("[CandyAI] Embedding endpoint returned HTTP #{response.code}")
      return
    end

    JSON.parse(response.body)
  end
  private_class_method :request_embedding

  def self.normalize_embedding(payload, fallback_model)
    vector = payload.dig('data', 0, 'embedding')
    unless valid_vector?(vector)
      Rails.logger.warn('[CandyAI] Embedding provider returned an unexpected vector shape')
      return
    end

    { vector: vector, model: payload['model'].presence || fallback_model }
  end
  private_class_method :normalize_embedding

  def self.embeddings_uri
    base_url = ENV.fetch('CANDYAI_AI_BASE_URL', 'https://api.openai.com/v1')
    uri = URI.join("#{base_url.chomp('/')}/", 'embeddings')
    raise ArgumentError, 'invalid embedding endpoint' unless %w[http https].include?(uri.scheme) && uri.host.present?
    raise ArgumentError, 'embedding endpoint credentials are not allowed' if uri.userinfo.present?

    uri
  end
  private_class_method :embeddings_uri

  def self.valid_vector?(vector)
    vector.is_a?(Array) && vector.length == DIMENSIONS && vector.all? { |value| value.is_a?(Numeric) }
  end
  private_class_method :valid_vector?
end
