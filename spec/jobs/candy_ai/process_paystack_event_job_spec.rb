# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::ProcessPaystackEventJob do
  let(:account) { create(:account) }
  let(:plan) do
    CandyAI::BillingPlan.create!(
      key: 'event-plan',
      name: 'Event',
      currency: 'KES',
      price_minor: 40_000,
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
      invoice_number: 'CANDY-TEST-3001',
      billing_name_snapshot: account.name,
      billing_email_snapshot: 'billing@example.com',
      currency: 'KES',
      subtotal_minor: 40_000,
      status: 'issued',
      due_on: Date.current + 14,
      issued_at: Time.current
    )
    record.items.create!(
      description: 'Event monthly subscription',
      item_type: 'subscription',
      quantity: 1,
      unit_amount_minor: 40_000
    )
    record
  end
  let(:transaction) do
    invoice.paystack_transactions.create!(
      account: account,
      reference: 'CANDYAI-event-3001',
      amount_minor: 40_000,
      currency: 'KES',
      customer_email: 'billing@example.com',
      status: 'pending'
    )
  end

  it 'verifies a successful charge with Paystack before settling it' do
    event = CandyAI::PaystackEvent.create!(
      event_key: 'event-success-digest',
      event_type: 'charge.success',
      reference: transaction.reference,
      payload: { 'data' => { 'reference' => transaction.reference } },
      signature_verified_at: Time.current
    )
    client = instance_double(CandyAI::PaystackClient, test_mode?: true)
    allow(client).to receive(:verify_transaction).with(transaction.reference).and_return(
      {
        'status' => 'success',
        'domain' => 'test',
        'reference' => transaction.reference,
        'amount' => 40_000,
        'currency' => 'KES',
        'customer' => { 'email' => 'billing@example.com' },
        'id' => 333_001
      }
    )
    allow(CandyAI::PaystackClient).to receive(:new).and_return(client)

    described_class.perform_now(event.id)

    expect(event.reload.status).to eq('processed')
    expect(invoice.reload.status).to eq('paid')
    expect(transaction.reload.status).to eq('success')
  end

  it 'marks a failed charge without activating a subscription' do
    event = CandyAI::PaystackEvent.create!(
      event_key: 'event-failed-digest',
      event_type: 'charge.failed',
      reference: transaction.reference,
      payload: { 'data' => { 'gateway_response' => 'Declined' } },
      signature_verified_at: Time.current
    )

    described_class.perform_now(event.id)

    expect(event.reload.status).to eq('processed')
    expect(transaction.reload.status).to eq('failed')
    expect(CandyAI::AccountSubscription.find_by(account: account)).to be_nil
  end

  it 'schedules recovery when another worker owns a recent processing lease' do
    event = CandyAI::PaystackEvent.create!(
      event_key: 'event-processing-digest',
      event_type: 'charge.success',
      reference: transaction.reference,
      payload: { 'data' => { 'reference' => transaction.reference } },
      status: 'processing',
      attempts: 1,
      signature_verified_at: Time.current
    )
    proxy = instance_double(ActiveJob::ConfiguredJob)
    allow(described_class).to receive(:set).with(wait: 6.minutes).and_return(proxy)
    expect(proxy).to receive(:perform_later).with(event.id)

    described_class.perform_now(event.id)

    expect(event.reload.status).to eq('processing')
  end

  it 'reclaims a stale processing event after its recovery lease expires' do
    event = CandyAI::PaystackEvent.create!(
      event_key: 'event-stale-processing-digest',
      event_type: 'charge.failed',
      reference: transaction.reference,
      payload: { 'data' => { 'gateway_response' => 'Declined' } },
      status: 'processing',
      attempts: 1,
      updated_at: 7.minutes.ago,
      signature_verified_at: Time.current
    )

    described_class.perform_now(event.id)

    expect(event.reload.status).to eq('processed')
    expect(transaction.reload.status).to eq('failed')
    expect(event.attempts).to eq(2)
  end

  it 'does not process an event that has already been completed' do
    event = CandyAI::PaystackEvent.create!(
      event_key: 'event-duplicate-digest',
      event_type: 'charge.success',
      reference: transaction.reference,
      payload: { 'data' => { 'reference' => transaction.reference } },
      status: 'processed',
      signature_verified_at: Time.current,
      processed_at: Time.current
    )

    expect(CandyAI::PaystackClient).not_to receive(:new)

    described_class.perform_now(event.id)

    expect(transaction.reload.status).to eq('pending')
  end
end
