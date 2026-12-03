# frozen_string_literal: true

class CandyAI::KnowledgeEmbeddingJob < ApplicationJob
  queue_as :default

  def perform(document_id)
    document = CandyAI::KnowledgeDocument.find_by(id: document_id)
    return unless document&.status == 'active'
    return if embedding_current?(document)

    source = { title: document.title, content: document.content }
    result = generate_embedding(source)
    persist_embedding(document, source, result) if result
  rescue ActiveRecord::RecordNotFound
    nil
  end

  private

  def embedding_current?(document)
    document.embedding.present? && document.embedding_model.present?
  end

  def generate_embedding(source)
    CandyAI::KnowledgeEmbedding.generate("#{source[:title]}\n\n#{source[:content]}")
  end

  def persist_embedding(document, source, result)
    # The provider call happens outside the lock. Recheck the source after it
    # returns so a slow response cannot overwrite a newer document embedding.
    document.with_lock do
      next unless document.status == 'active' && source_unchanged?(document, source)
      next if embedding_current?(document)

      document.update!(
        embedding: result.fetch(:vector),
        embedding_model: result.fetch(:model),
        embedding_generated_at: Time.current
      )
    end
  end

  def source_unchanged?(document, source)
    document.title == source[:title] && document.content == source[:content]
  end
end
