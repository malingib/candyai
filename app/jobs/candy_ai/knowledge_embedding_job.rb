# frozen_string_literal: true

class CandyAI::KnowledgeEmbeddingJob < ApplicationJob
  queue_as :low

  def perform(document_id)
    document = CandyAI::KnowledgeDocument.find_by(id: document_id)
    return unless document&.status == 'active'
    return if document.embedding.present? && document.embedding_model.present?

    source_title = document.title
    source_content = document.content
    result = CandyAI::KnowledgeEmbedding.generate("#{source_title}\n\n#{source_content}")
    return unless result

    # The provider call happens outside the lock. Recheck the source after it
    # returns so a slow response cannot overwrite a newer document embedding.
    document.with_lock do
      next unless document.status == 'active'
      next unless document.title == source_title && document.content == source_content
      next if document.embedding.present? && document.embedding_model.present?

      document.update!(
        embedding: result.fetch(:vector),
        embedding_model: result.fetch(:model),
        embedding_generated_at: Time.current
      )
    end
  rescue ActiveRecord::RecordNotFound
    nil
  end
end
