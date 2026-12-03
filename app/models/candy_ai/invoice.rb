# frozen_string_literal: true

class CandyAI::Invoice < ApplicationRecord
  self.table_name = 'candy_ai_invoices'

  STATUSES = %w[issued paid void].freeze

  belongs_to :account
  belongs_to :account_subscription, optional: true
  belongs_to :billing_plan, optional: true
  has_many :items, class_name: 'CandyAI::InvoiceItem', inverse_of: :invoice, dependent: :destroy
  has_many :payments, class_name: 'CandyAI::InvoicePayment', inverse_of: :invoice,
                      dependent: :restrict_with_error
  has_many :paystack_transactions, class_name: 'CandyAI::PaystackTransaction', inverse_of: :invoice,
                                   dependent: :restrict_with_error

  validates :invoice_number, :billing_email_snapshot, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :currency, inclusion: { in: %w[KES USD] }
  validates :subtotal_minor, numericality: { only_integer: true, greater_than: 0 }

  def paid_minor
    payments.where(reversed_at: nil).sum(:amount_minor)
  end

  def balance_minor
    [subtotal_minor - paid_minor, 0].max
  end
end
