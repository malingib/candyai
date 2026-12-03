# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::PreparePaystackCheckout do
  let(:account) { create(:account) }
  let(:plan) do
    CandyAI::BillingPlan.create!(
      key: 'checkout-plan',
      name: 'Checkout',
      currency: 'KES',
      price_minor: 50_000,
      setup_fee_minor: 0,
      billing_interval: 'month',
      billing_interval_count: 1,
      entitlements: {}
    )
  end
  let(:invoice) do
    record = CandyAI::Invoice.create!(
      account: account,
      billing_plan: plan,
      invoice_number: 'CANDY-TEST-1001',
      billing_name_snapshot: account.name,
      billing_email_snapshot: 'billing@example.com',
      currency: 'KES',
      subtotal_minor: 50_000,
      status: 'issued',
      due_on: Date.current + 14,
      issued_at: Time.current
    )
    record.items.create!(
      description: 'Checkout monthly subscription',
      item_type: 'subscription',
      quantity: 1,
      unit_amount_minor: 50_000
    )
    record
  end

  it 'initializes checkout using the persisted invoice balance' do
    client = instance_double(CandyAI::PaystackClient)
    allow(CandyAI::PaystackClient).to receive(:new).and_return(client)
    expect(client).to receive(:initialize_transaction).with(
      hash_including(email: 'billing@example.com', amount_minor: 50_000, currency: 'KES')
    ).and_return(
      'authorization_url' => 'https://checkout.paystack.com/example',
      'access_code' => 'access-example'
    )

    transaction = described_class.call(invoice: invoice)

    expect(transaction.status).to eq('pending')
    expect(transaction.authorization_url).to eq('https://checkout.paystack.com/example')
    expect(transaction.reference).to start_with('CANDYAI-')
  end

  it 'reuses an existing pending checkout instead of creating a second charge' do
    existing = invoice.paystack_transactions.create!(
      account: account,
      reference: 'CANDYAI-existing-123',
      amount_minor: 50_000,
      currency: 'KES',
      customer_email: 'billing@example.com',
      status: 'pending',
      authorization_url: 'https://checkout.paystack.com/existing'
    )

    expect(CandyAI::PaystackClient).not_to receive(:new)

    expect(described_class.call(invoice: invoice)).to eq(existing)
    expect(invoice.paystack_transactions.count).to eq(1)
  end

  it 'does not start checkout for a settled invoice' do
    invoice.update!(status: 'paid', paid_at: Time.current)

    expect { described_class.call(invoice: invoice) }
      .to raise_error(ArgumentError, 'invoice is not payable')
  end
end
