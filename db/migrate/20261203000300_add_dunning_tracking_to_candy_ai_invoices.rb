# frozen_string_literal: true

class AddDunningTrackingToCandyAIInvoices < ActiveRecord::Migration[7.0]
  def change
    add_column :candy_ai_invoices, :last_dunning_notice_at, :datetime
    add_column :candy_ai_invoices, :dunning_notice_count, :integer, null: false, default: 0
    add_check_constraint :candy_ai_invoices, 'dunning_notice_count >= 0',
                         name: 'candy_ai_invoices_dunning_notice_count'
  end
end
