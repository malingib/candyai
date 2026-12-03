# frozen_string_literal: true

class CandyAI::InvoicePayment < ApplicationRecord
  self.table_name = 'candy_ai_invoice_payments'

  METHODS = %w[paystack bank_transfer manual].freeze

  belongs_to :invoice, class_name: 'CandyAI::Invoice'

  validates :amount_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :method, inclusion: { in: METHODS }
end
