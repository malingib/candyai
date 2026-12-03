# frozen_string_literal: true

class CandyAI::AccountSubscription < ApplicationRecord
  self.table_name = 'candy_ai_account_subscriptions'

  STATUSES = %w[pending active past_due suspended canceled].freeze

  belongs_to :account
  belongs_to :billing_plan, class_name: 'CandyAI::BillingPlan'
  has_many :invoices, class_name: 'CandyAI::Invoice', dependent: :restrict_with_error

  validates :status, inclusion: { in: STATUSES }
  validates :currency, inclusion: { in: %w[KES USD] }
  validates :price_minor, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :billing_interval, inclusion: { in: %w[month year] }
  validates :billing_interval_count, numericality: { only_integer: true, greater_than: 0 }
  validates :billing_email, format: { with: /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/ }
end
