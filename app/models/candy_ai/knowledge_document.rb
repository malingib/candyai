# frozen_string_literal: true

class CandyAI::KnowledgeDocument < ApplicationRecord
  self.table_name = 'candy_ai_knowledge_documents'

  belongs_to :account
  belongs_to :inbox, optional: true

  has_neighbors :embedding
  has_many :knowledge_chunks, class_name: 'CandyAI::KnowledgeChunk', dependent: :delete_all

  SOURCES = %w[text url].freeze
  STATUSES = %w[active archived].freeze

  validates :title, :content, presence: true
  validates :source_type, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }

  scope :active, -> { where(status: 'active') }
  scope :for_inbox, ->(inbox) { where(inbox: [nil, inbox]) }

  before_save :clear_stale_embedding, if: :embedding_source_changed?
  after_commit :refresh_chunks, on: [:create, :update], if: :chunk_refresh_required?
  after_commit :enqueue_embedding, on: [:create, :update], if: :embedding_refresh_required?

  def archive!
    update!(status: 'archived')
  end

  private

  def chunk_refresh_required?
    saved_change_to_content? || saved_change_to_status?
  end

  def refresh_chunks
    return knowledge_chunks.delete_all unless status == 'active'

    CandyAI::KnowledgeChunking.refresh!(self)
  end

  def embedding_source_changed?
    will_save_change_to_title? || will_save_change_to_content?
  end

  def clear_stale_embedding
    self.embedding = nil
    self.embedding_model = nil
    self.embedding_generated_at = nil
  end

  def embedding_refresh_required?
    return false unless status == 'active'

    saved_change_to_title? || saved_change_to_content? ||
      (saved_change_to_status? && embedding.blank?)
  end

  def enqueue_embedding
    CandyAI::KnowledgeEmbeddingJob.perform_later(id)
  end
end
