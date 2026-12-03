# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::SettlePaystackInvoice do
  let(:account) { create(:account) }
  let(:plan) do
    CandyAI::BillingPlan.create!(
      key: 'settlement-plan',
      name: 'Settlement',
      currency: 'KES',
      price_minor: 80_000,
      setup_fee_minor: 0,
      billing_interval: 'month',
      billing_interval_count: 1,
      entitlements: { 'ai' => true }
    )
  end
  let(:invoice) do
    record = CandyAI::Invoice.create!(
      account: account,
      billing_plan: plan,
      invoice_number: 'CANDY-TEST-2001',
      billing_name_snapshot: account.name,
      billing_email_snapshot: 'billing@example.com',
      currency: 'KES',
      subtotal_minor: 80_000,
      status: 'issued',
      due_on: Date.current + 14,
      issued_at: Time.current
    )
    record.items.create!(
      description: 'Settlement monthly subscription',
      item_type: 'subscription',
      quantity: 1,
      unit_amount_minor: 80_000
    )
    record
  end
  let(:transaction) do
    invoice.paystack_transactions.create!(
      account: account,
      reference: 'CANDYAI-settlement-2001',
      amount_minor: 80_000,
      currency: 'KES',
      customer_email: 'billing@example.com',
      status: 'pending'
    )
  end
  let(:verified) do
    {
      'status' => 'success',
      'reference' => transaction.reference,
      'amount' => 80_000,
      'currency' => 'KES',
      'customer' => { 'email' => 'billing@example.com' },
      'id' => 123_456
    }
  end

  it 'settles a verified payment once and activates the account subscription' do
    result = described_class.call(transaction: transaction, verified: verified)

    expect(result[:settled]).to be(true)
    expect(invoice.reload.status).to eq('paid')
    expect(invoice.payments.where(method: 'paystack').count).to eq(1)
    expect(transaction.reload.status).to eq('success')
    expect(CandyAI::AccountSubscription.find_by!(account: account).status).to eq('active')
  end

  it 'is idempotent when the same transaction is processed again' do
    described_class.call(transaction: transaction, verified: verified)

    result = described_class.call(transaction: transaction, verified: verified)

    expect(result[:duplicate]).to be(true)
    expect(invoice.payments.where(method: 'paystack').count).to eq(1)
  end

  it 'places a verified amount mismatch into manual review without granting access' do
    mismatched = verified.merge('amount' => 79_999)

    result = described_class.call(transaction: transaction, verified: mismatched)

    expect(result[:requires_review]).to be(true)
    expect(transaction.reload.status).to eq('review')
    expect(invoice.reload.status).to eq('issued')
    expect(CandyAI::AccountSubscription.find_by(account: account)).to be_nil
  end
end
