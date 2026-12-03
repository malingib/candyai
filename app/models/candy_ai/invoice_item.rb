# frozen_string_literal: true

class CandyAI::InvoiceItem < ApplicationRecord
  self.table_name = 'candy_ai_invoice_items'

  belongs_to :invoice, class_name: 'CandyAI::Invoice'

  validates :description, presence: true, length: { maximum: 240 }
  validates :item_type, inclusion: { in: %w[subscription setup_fee other] }
  validates :quantity, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 10_000 }
  validates :unit_amount_minor, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def line_total_minor
    quantity * unit_amount_minor
  end
end
