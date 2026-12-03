# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::DunningService do
  let(:account) { create(:account) }
  let(:plan) do
    CandyAI::BillingPlan.create!(
      key: 'dunning-plan',
      name: 'Dunning',
      currency: 'KES',
      price_minor: 10_000,
      setup_fee_minor: 0,
      billing_interval: 'month',
      billing_interval_count: 1,
      entitlements: {}
    )
  end
  let(:subscription) do
    CandyAI::AccountSubscription.create!(
      account: account,
      billing_plan: plan,
      status: 'active',
      currency: 'KES',
      price_minor: 10_000,
      billing_interval: 'month',
      billing_interval_count: 1,
      billing_email: 'billing@example.com',
      current_period_starts_at: 1.month.ago,
      current_period_ends_at: 1.day.ago
    )
  end
  let(:invoice) do
    CandyAI::Invoice.create!(
      account: account,
      billing_plan: plan,
      invoice_number: 'CANDY-DUNNING-001',
      billing_name_snapshot: account.name,
      billing_email_snapshot: 'billing@example.com',
      currency: 'KES',
      subtotal_minor: 10_000,
      status: 'issued',
      due_on: 2.days.ago.to_date,
      issued_at: 16.days.ago
    )
  end

  before do
    subscription
    invoice
    allow(described_class).to receive(:smtp_configured?).and_return(false)
    allow(described_class).to receive(:configured_grace_days).and_return(nil)
  end

  it 'marks an overdue subscription past due without inventing a grace period' do
    described_class.call(now: Time.current)

    expect(subscription.reload.status).to eq('past_due')
    expect(subscription.grace_ends_at).to be_nil
  end

  it 'marks pending subscriptions past due when their invoice is overdue' do
    subscription.update!(status: 'pending')

    described_class.call(now: Time.current)

    expect(subscription.reload.status).to eq('past_due')
  end

  it 'sets a configured grace period and suspends only after it expires' do
    allow(described_class).to receive(:configured_grace_days).and_return(5)

    described_class.call(now: Time.current)
    expect(subscription.reload.status).to eq('past_due')
    expect(subscription.grace_ends_at).to be_within(1.second).of(invoice.due_on.in_time_zone.end_of_day + 5.days)

    described_class.call(now: 6.days.from_now)
    expect(subscription.reload.status).to eq('suspended')
  end

  it 'does not change a canceled subscription' do
    subscription.update!(status: 'canceled')
    allow(described_class).to receive(:configured_grace_days).and_return(5)

    described_class.call(now: Time.current)

    expect(subscription.reload.status).to eq('canceled')
    expect(subscription.grace_ends_at).to be_nil
  end

  it 'sends reminders for overdue invoices even before a subscription exists' do
    subscription.destroy!
    allow(described_class).to receive(:smtp_configured?).and_return(true)
    delivery = instance_double(ActionMailer::MessageDelivery, deliver_later: true)
    mailer = instance_double(CandyAI::BillingMailer, payment_overdue: delivery)
    expect(CandyAI::BillingMailer).to receive(:with).with(invoice: invoice).and_return(mailer)

    described_class.call(now: Time.current)

    expect(invoice.reload.dunning_notice_count).to eq(1)
  end

  it 'sends an overdue notice and records the successful delivery time' do
    allow(described_class).to receive(:smtp_configured?).and_return(true)
    mail = instance_double(ActionMailer::MessageDelivery)
    mailer = instance_double(CandyAI::BillingMailer, payment_overdue: mail)
    allow(CandyAI::BillingMailer).to receive(:with).and_return(mailer)
    expect(mail).to receive(:deliver_later)

    described_class.call(now: Time.current)

    expect(invoice.reload.dunning_notice_count).to eq(1)
    expect(invoice.last_dunning_notice_at).to be_present
  end

  it 'does not send another notice before the configured reminder interval' do
    invoice.update!(last_dunning_notice_at: 2.hours.ago, dunning_notice_count: 1)
    allow(described_class).to receive(:smtp_configured?).and_return(true)
    expect(CandyAI::BillingMailer).not_to receive(:with)

    described_class.call(now: Time.current)
  end
end
