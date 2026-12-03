# frozen_string_literal: true

class CandyAI::SettlePaystackInvoice
  def self.call(transaction:, verified:)
    invoice = transaction.invoice
    invoice.with_lock do
      transaction.lock!
      transaction.reload
      next({ duplicate: true, settled: true }) if transaction.status == 'success'
      unless transaction.status.in?(%w[initializing pending])
        next mark_for_review(transaction, 'Checkout is not in a settleable state')
      end
      unless payment_matches?(transaction, invoice, verified)
        next mark_for_review(transaction, 'Verified Paystack transaction did not match the invoice')
      end

      record_payment!(transaction, invoice, verified)
      { duplicate: false, settled: true, invoice_id: invoice.id }
    end
  end

  def self.payment_matches?(transaction, invoice, verified)
    valid_transaction_identity?(transaction, verified) &&
      valid_invoice_balance?(transaction, invoice)
  end
  private_class_method :payment_matches?

  def self.valid_transaction_identity?(transaction, verified)
    verified['status'] == 'success' && verified['reference'] == transaction.reference &&
      parse_minor_amount(verified['amount']) == transaction.amount_minor &&
      verified['currency'].to_s.upcase == transaction.currency &&
      verified.dig('customer', 'email').to_s.strip.downcase == transaction.customer_email &&
      verified['id'].present?
  end
  private_class_method :valid_transaction_identity?

  def self.valid_invoice_balance?(transaction, invoice)
    transaction.account_id == invoice.account_id && invoice.status == 'issued' &&
      invoice.balance_minor == transaction.amount_minor
  end
  private_class_method :valid_invoice_balance?

  def self.record_payment!(transaction, invoice, verified)
    CandyAI::InvoicePayment.create!(
      invoice: invoice,
      amount_minor: transaction.amount_minor,
      method: 'paystack',
      reference: transaction.reference,
      paid_at: Time.current
    )
    invoice.update!(status: 'paid', paid_at: Time.current)
    transaction.update!(
      status: 'success',
      gateway_transaction_id: verified['id'].to_s,
      gateway_response: safe_gateway_response(verified),
      paid_at: Time.current,
      failure_reason: nil
    )
    activate_subscription!(invoice) if invoice.items.exists?(item_type: 'subscription')
  end
  private_class_method :record_payment!

  def self.parse_minor_amount(value)
    Integer(value.to_s, 10)
  rescue ArgumentError, TypeError
    nil
  end
  private_class_method :parse_minor_amount

  def self.mark_for_review(transaction, reason)
    transaction.update!(status: 'review', failure_reason: reason)
    { settled: false, requires_review: true, reason: reason }
  end
  private_class_method :mark_for_review

  def self.activate_subscription!(invoice)
    plan = invoice.billing_plan
    raise ActiveRecord::RecordNotFound, 'invoice billing plan is missing' unless plan

    subscription = CandyAI::AccountSubscription.find_or_initialize_by(account: invoice.account)
    starts_at = [subscription.current_period_ends_at, Time.current].compact.max
    ends_at = period_end(plan, starts_at)
    subscription.update!(
      billing_plan: plan,
      status: 'active',
      currency: plan.currency,
      price_minor: plan.price_minor,
      billing_interval: plan.billing_interval,
      billing_interval_count: plan.billing_interval_count,
      billing_email: invoice.billing_email_snapshot,
      current_period_starts_at: starts_at,
      current_period_ends_at: ends_at,
      grace_ends_at: nil,
      canceled_at: nil,
      cancel_at_period_end: false
    )
  end
  private_class_method :activate_subscription!

  def self.period_end(plan, starts_at)
    return starts_at.advance(years: plan.billing_interval_count) if plan.billing_interval == 'year'

    starts_at.advance(months: plan.billing_interval_count)
  end
  private_class_method :period_end

  def self.safe_gateway_response(verified)
    verified.slice('status', 'channel', 'paid_at', 'gateway_response').compact
  end
  private_class_method :safe_gateway_response
end
