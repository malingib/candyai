# frozen_string_literal: true

class CandyAI::PaystackTransaction < ApplicationRecord
  self.table_name = 'candy_ai_paystack_transactions'

  STATUSES = %w[initializing pending success failed review].freeze

  belongs_to :account
  belongs_to :invoice, class_name: 'CandyAI::Invoice'

  validates :reference, presence: true, uniqueness: true,
                        format: { with: /\A[A-Za-z0-9.=-]{1,100}\z/ }
  validates :customer_email, format: { with: /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/ }
  validates :amount_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :currency, inclusion: { in: %w[KES USD] }
  validates :status, inclusion: { in: STATUSES }

  validate :invoice_belongs_to_account

  scope :open, -> { where(status: %w[initializing pending]) }

  private

  def invoice_belongs_to_account
    return if invoice.blank? || account_id == invoice.account_id

    errors.add(:invoice, 'must belong to the same account')
  end
end
