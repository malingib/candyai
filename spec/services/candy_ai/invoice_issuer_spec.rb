# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::InvoiceIssuer do
  let(:account) { create(:account) }
  let(:plan) do
    CandyAI::BillingPlan.create!(
      key: 'starter-monthly',
      name: 'Starter',
      currency: 'KES',
      price_minor: 120_000,
      setup_fee_minor: 30_000,
      billing_interval: 'month',
      billing_interval_count: 1,
      entitlements: { 'assist' => true }
    )
  end

  it 'creates an invoice using server-owned plan prices and itemized charges' do
    result = described_class.call(account: account, plan: plan, billing_email: 'billing@example.com')

    expect(result[:invoice].subtotal_minor).to eq(150_000)
    expect(result[:invoice].items.pluck(:item_type)).to contain_exactly('subscription', 'setup_fee')
  end

  it 'charges a setup fee only once after a previous setup invoice is paid' do
    first = described_class.call(account: account, plan: plan, billing_email: 'billing@example.com')[:invoice]
    first.payments.create!(amount_minor: first.subtotal_minor, method: 'manual', reference: 'manual-1', paid_at: Time.current)
    first.update!(status: 'paid', paid_at: Time.current)

    second = described_class.call(account: account, plan: plan, billing_email: 'billing@example.com')[:invoice]

    expect(second.subtotal_minor).to eq(120_000)
    expect(second.items.pluck(:item_type)).to contain_exactly('subscription')
  end

  it 'activates a free plan without creating a payment invoice' do
    free_plan = CandyAI::BillingPlan.create!(
      key: 'free-tier',
      name: 'Free',
      currency: 'KES',
      price_minor: 0,
      setup_fee_minor: 0,
      billing_interval: 'month',
      billing_interval_count: 1,
      entitlements: {}
    )

    result = described_class.call(account: account, plan: free_plan, billing_email: 'owner@example.com')

    expect(result[:invoice]).to be_nil
    expect(result[:subscription].status).to eq('active')
    expect(result[:subscription].billing_plan).to eq(free_plan)
  end

  it 'rejects invalid billing email addresses' do
    expect do
      described_class.call(account: account, plan: plan, billing_email: 'not-an-email')
    end.to raise_error(ArgumentError, 'a valid billing email is required')
  end
end
