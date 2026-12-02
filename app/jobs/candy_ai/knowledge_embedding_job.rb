# frozen_string_literal: true

class CandyAI::KnowledgeEmbeddingJob < ApplicationJob
  queue_as :low

  def perform(document_id)
    document = CandyAI::KnowledgeDocument.find_by(id: document_id)
    return unless document&.status == 'active'
    return if document.embedding.present? && document.embedding_model.present?

    result = CandyAI::KnowledgeEmbedding.generate("#{document.title}\n\n#{document.content}")
    return unless result

    document.update_columns(
      embedding: result.fetch(:vector),
      embedding_model: result.fetch(:model),
      embedding_generated_at: Time.current,
      updated_at: Time.current
    )
  end
end
