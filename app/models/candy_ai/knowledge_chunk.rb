# frozen_string_literal: true

class CandyAI::KnowledgeChunk < ApplicationRecord
  self.table_name = 'candy_ai_knowledge_chunks'

  belongs_to :knowledge_document, class_name: 'CandyAI::KnowledgeDocument'

  validates :position, :start_offset, :end_offset, :content, presence: true
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :start_offset, :end_offset, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
