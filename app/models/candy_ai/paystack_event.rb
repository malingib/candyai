# frozen_string_literal: true

class CandyAI::PaystackEvent < ApplicationRecord
  self.table_name = 'candy_ai_paystack_events'

  STATUSES = %w[received processing processed failed].freeze

  validates :event_key, :event_type, presence: true
  validates :event_key, uniqueness: true
  validates :status, inclusion: { in: STATUSES }
  validates :attempts, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :pending, -> { where(status: %w[received failed]).order(:created_at) }
end
