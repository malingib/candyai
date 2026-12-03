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

      amount = parse_minor_amount(verified['amount'])
      email = verified.dig('customer', 'email').to_s.strip.downcase
      gateway_id = verified['id'].to_s
      matches = verified['status'] == 'success' &&
                verified['reference'] == transaction.reference &&
                amount == transaction.amount_minor &&
                verified['currency'].to_s.upcase == transaction.currency &&
                email == transaction.customer_email &&
                gateway_id.present? &&
                transaction.account_id == invoice.account_id &&
                invoice.status == 'issued' &&
                invoice.balance_minor == transaction.amount_minor

      next mark_for_review(transaction, 'Verified Paystack transaction did not match the invoice') unless matches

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
        gateway_transaction_id: gateway_id,
        gateway_response: safe_gateway_response(verified),
        paid_at: Time.current,
        failure_reason: nil
      )

      activate_subscription!(invoice) if invoice.items.where(item_type: 'subscription').exists?
      { duplicate: false, settled: true, invoice_id: invoice.id }
    end
  end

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
    ends_at = plan.billing_interval == 'year' ? starts_at.advance(years: plan.billing_interval_count) :
      starts_at.advance(months: plan.billing_interval_count)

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

  def self.safe_gateway_response(verified)
    {
      status: verified['status'],
      channel: verified['channel'],
      paid_at: verified['paid_at'],
      gateway_response: verified['gateway_response']
    }.compact
  end
  private_class_method :safe_gateway_response
end
