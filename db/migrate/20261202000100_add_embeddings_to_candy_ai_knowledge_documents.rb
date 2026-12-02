# frozen_string_literal: true

class AddEmbeddingsToCandyAIKnowledgeDocuments < ActiveRecord::Migration[7.0]
  def change
    enable_extension 'vector' unless extension_enabled?('vector')

    add_column :candy_ai_knowledge_documents, :embedding, :vector, limit: 1536
    add_column :candy_ai_knowledge_documents, :embedding_model, :string
    add_column :candy_ai_knowledge_documents, :embedding_generated_at, :datetime
  end
end
