# frozen_string_literal: true

class CreateCandyAIBilling < ActiveRecord::Migration[7.0]
  def change
    create_billing_plans
    create_account_subscriptions
    create_invoices
    create_invoice_items
    create_paystack_transactions
    create_invoice_payments
    create_paystack_events
  end

  def create_billing_plans
      create_table :candy_ai_billing_plans do |t|
        t.string :key, null: false
        t.string :name, null: false
        t.text :description, null: false, default: ''
        t.string :currency, null: false, default: 'KES'
        t.bigint :price_minor, null: false, default: 0
        t.bigint :setup_fee_minor, null: false, default: 0
        t.string :billing_interval, null: false, default: 'month'
        t.integer :billing_interval_count, null: false, default: 1
        t.jsonb :entitlements, null: false, default: {}
        t.boolean :active, null: false, default: true
        t.integer :position, null: false, default: 0
        t.timestamps
      end
      add_index :candy_ai_billing_plans, :key, unique: true
      add_check_constraint :candy_ai_billing_plans, "currency IN ('KES', 'USD')", name: 'candy_ai_billing_plans_currency'
      add_check_constraint :candy_ai_billing_plans,
                           'price_minor >= 0 AND setup_fee_minor >= 0',
                           name: 'candy_ai_billing_plans_nonnegative_prices'
      add_check_constraint :candy_ai_billing_plans, 'billing_interval_count > 0',
                           name: 'candy_ai_billing_plans_interval_count'
      add_check_constraint :candy_ai_billing_plans, "billing_interval IN ('month', 'year')",
                           name: 'candy_ai_billing_plans_interval'
  end

  def create_account_subscriptions
      create_table :candy_ai_account_subscriptions do |t|
        t.references :account, type: :integer, null: false, foreign_key: true, index: { unique: true }
        t.references :billing_plan, null: false, foreign_key: { to_table: :candy_ai_billing_plans }
        t.string :status, null: false, default: 'pending'
        t.string :currency, null: false
        t.bigint :price_minor, null: false
        t.string :billing_interval, null: false, default: 'month'
        t.integer :billing_interval_count, null: false, default: 1
        t.string :billing_email, null: false
        t.string :paystack_customer_code
        t.string :paystack_subscription_code
        t.string :authorization_code
        t.datetime :current_period_starts_at
        t.datetime :current_period_ends_at
        t.datetime :grace_ends_at
        t.boolean :cancel_at_period_end, null: false, default: false
        t.datetime :canceled_at
        t.timestamps
      end
      add_check_constraint :candy_ai_account_subscriptions,
                           "status IN ('pending', 'active', 'past_due', 'suspended', 'canceled')",
                           name: 'candy_ai_account_subscriptions_status'
      add_check_constraint :candy_ai_account_subscriptions,
                           "currency IN ('KES', 'USD') AND price_minor >= 0",
                           name: 'candy_ai_account_subscriptions_price'
      add_check_constraint :candy_ai_account_subscriptions, "billing_interval IN ('month', 'year')",
                           name: 'candy_ai_account_subscriptions_interval'
      add_check_constraint :candy_ai_account_subscriptions, 'billing_interval_count > 0',
                           name: 'candy_ai_account_subscriptions_interval_count'
  end

  def create_invoices
      create_table :candy_ai_invoices do |t|
        t.string :invoice_number, null: false
        t.references :account, type: :integer, null: false, foreign_key: true
        t.references :account_subscription, null: true, foreign_key: { to_table: :candy_ai_account_subscriptions }
        t.references :billing_plan, null: true, foreign_key: { to_table: :candy_ai_billing_plans }
        t.string :billing_name_snapshot, null: false, default: ''
        t.string :billing_email_snapshot, null: false
        t.string :currency, null: false
        t.bigint :subtotal_minor, null: false
        t.string :status, null: false, default: 'issued'
        t.date :due_on, null: false
        t.text :notes, null: false, default: ''
        t.datetime :issued_at, null: false
        t.datetime :paid_at
        t.timestamps
      end
      add_index :candy_ai_invoices, :invoice_number, unique: true
      add_index :candy_ai_invoices, [:account_id, :issued_at]
      add_index :candy_ai_invoices, :account_id, unique: true,
                                                 where: "status = 'issued'", name: 'idx_candy_ai_one_open_invoice_per_account'
      add_check_constraint :candy_ai_invoices, "currency IN ('KES', 'USD')", name: 'candy_ai_invoices_currency'
      add_check_constraint :candy_ai_invoices, 'subtotal_minor > 0', name: 'candy_ai_invoices_positive_total'
      add_check_constraint :candy_ai_invoices, "status IN ('issued', 'paid', 'void')", name: 'candy_ai_invoices_status'
  end

  def create_invoice_items
      create_table :candy_ai_invoice_items do |t|
        t.references :invoice, null: false, foreign_key: { to_table: :candy_ai_invoices }
        t.string :description, null: false
        t.string :item_type, null: false, default: 'other'
        t.integer :quantity, null: false, default: 1
        t.bigint :unit_amount_minor, null: false
        t.timestamps
      end
      add_check_constraint :candy_ai_invoice_items, 'quantity BETWEEN 1 AND 10000',
                           name: 'candy_ai_invoice_items_quantity'
      add_check_constraint :candy_ai_invoice_items, "item_type IN ('subscription', 'setup_fee', 'other')",
                           name: 'candy_ai_invoice_items_type'
      add_check_constraint :candy_ai_invoice_items, 'unit_amount_minor >= 0', name: 'candy_ai_invoice_items_price'
  end

  def create_paystack_transactions
      create_table :candy_ai_paystack_transactions do |t|
        t.references :account, type: :integer, null: false, foreign_key: true
        t.references :invoice, null: false, foreign_key: { to_table: :candy_ai_invoices }
        t.string :reference, null: false
        t.bigint :amount_minor, null: false
        t.string :currency, null: false
        t.string :customer_email, null: false
        t.string :status, null: false, default: 'initializing'
        t.text :authorization_url
        t.string :access_code
        t.string :gateway_transaction_id
        t.jsonb :gateway_response, null: false, default: {}
        t.string :failure_reason
        t.datetime :paid_at
        t.timestamps
      end
      add_index :candy_ai_paystack_transactions, :reference, unique: true
      add_index :candy_ai_paystack_transactions, :gateway_transaction_id, unique: true,
                                                                          where: 'gateway_transaction_id IS NOT NULL', name: 'idx_candy_ai_paystack_gateway_transaction'
      add_index :candy_ai_paystack_transactions, :invoice_id, unique: true,
                                                              where: "status IN ('initializing', 'pending')", name: 'idx_candy_ai_paystack_open_invoice'
      add_check_constraint :candy_ai_paystack_transactions, 'amount_minor > 0', name: 'candy_ai_paystack_amount_positive'
      add_check_constraint :candy_ai_paystack_transactions, "currency IN ('KES', 'USD')",
                           name: 'candy_ai_paystack_currency'
      add_check_constraint :candy_ai_paystack_transactions,
                           "status IN ('initializing', 'pending', 'success', 'failed', 'review')",
                           name: 'candy_ai_paystack_status'
  end

  def create_invoice_payments
      create_table :candy_ai_invoice_payments do |t|
        t.references :invoice, null: false, foreign_key: { to_table: :candy_ai_invoices }
        t.bigint :amount_minor, null: false
        t.string :method, null: false
        t.string :reference, null: false, default: ''
        t.datetime :paid_at, null: false
        t.datetime :reversed_at
        t.string :reversal_reason, null: false, default: ''
        t.timestamps
      end
      add_index :candy_ai_invoice_payments, :reference, unique: true,
                                                        where: "method = 'paystack' AND reference <> ''", name: 'idx_candy_ai_invoice_payments_paystack_ref'
      add_check_constraint :candy_ai_invoice_payments, 'amount_minor > 0',
                           name: 'candy_ai_invoice_payments_amount_positive'
      add_check_constraint :candy_ai_invoice_payments,
                           "method IN ('paystack', 'bank_transfer', 'manual')",
                           name: 'candy_ai_invoice_payments_method'
  end

  def create_paystack_events
      create_table :candy_ai_paystack_events do |t|
        t.string :event_key, null: false
        t.string :event_type, null: false
        t.string :reference
        t.jsonb :payload, null: false, default: {}
        t.string :status, null: false, default: 'received'
        t.integer :attempts, null: false, default: 0
        t.datetime :signature_verified_at, null: false
        t.datetime :processed_at
        t.text :last_error
        t.timestamps
      end
      add_index :candy_ai_paystack_events, :event_key, unique: true
      add_index :candy_ai_paystack_events, [:status, :created_at]
      add_check_constraint :candy_ai_paystack_events,
                           "status IN ('received', 'processing', 'processed', 'failed')",
                           name: 'candy_ai_paystack_events_status'
    end
  end

end
