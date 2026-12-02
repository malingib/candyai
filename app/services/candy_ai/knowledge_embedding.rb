# frozen_string_literal: true

# Generates embeddings through the application's configured RubyLLM provider.
# Embedding failures are non-fatal: retrieval continues to use lexical search.
class CandyAI::KnowledgeEmbedding
  DEFAULT_MODEL = 'text-embedding-3-small'
  DIMENSIONS = 1536

  def self.generate(text)
    return if text.blank?

    model = ENV.fetch('CANDY_AI_EMBEDDING_MODEL', DEFAULT_MODEL)
    result = RubyLLM.embed(text.to_s, model: model, dimensions: DIMENSIONS)
    vector = result.vectors

    unless vector.is_a?(Array) && vector.length == DIMENSIONS && vector.all? { |value| value.is_a?(Numeric) }
      Rails.logger.warn('[CandyAI] Embedding provider returned an unexpected vector shape')
      return
    end

    { vector: vector, model: result.model.presence || model }
  rescue StandardError => e
    Rails.logger.warn("[CandyAI] Embedding generation unavailable (#{e.class.name})")
    nil
  end
end
