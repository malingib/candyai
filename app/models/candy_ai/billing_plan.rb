# frozen_string_literal: true

class CandyAI::BillingPlan < ApplicationRecord
  self.table_name = 'candy_ai_billing_plans'

  has_many :account_subscriptions, class_name: 'CandyAI::AccountSubscription', dependent: :restrict_with_error
  has_many :invoices, class_name: 'CandyAI::Invoice', dependent: :restrict_with_error

  validates :key, :name, presence: true
  validates :key, uniqueness: true, format: { with: /\A[a-z0-9][a-z0-9_-]{1,79}\z/ }
  validates :currency, inclusion: { in: %w[KES USD] }
  validates :monthly_price_minor, :setup_fee_minor, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :billing_interval_count, numericality: { only_integer: true, greater_than: 0 }
  validates :entitlements, inclusion: { in: ->(value) { value.is_a?(Hash) } }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:position, :name) }
end
