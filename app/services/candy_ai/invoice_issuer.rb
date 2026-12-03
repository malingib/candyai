# frozen_string_literal: true

class CandyAI::InvoiceIssuer
  def self.call(account:, plan:, billing_email:, billing_name: nil)
    raise ArgumentError, 'billing plan is not available' unless plan.active?

    email = billing_email.to_s.strip.downcase
    raise ArgumentError, 'a valid billing email is required' unless email.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)

    account.with_lock do
      existing_invoice = CandyAI::Invoice.where(account: account, status: 'issued').order(:issued_at).first
      if existing_invoice
        if existing_invoice.billing_plan_id == plan.id
          next({ invoice: existing_invoice, subscription: nil })
        end

        raise ArgumentError, 'an unpaid invoice already exists for this account'
      end

      setup_fee_paid = CandyAI::Invoice.joins(:items, :payments)
                                       .where(
                                        account: account,
                                        status: 'paid',
                                        candy_ai_invoice_payments: { reversed_at: nil }
                                      )
                                       .where(candy_ai_invoice_items: { item_type: 'setup_fee' })
                                       .exists?
      line_items = []
      if plan.setup_fee_minor.positive? && !setup_fee_paid
        line_items << {
          description: "#{plan.name} one-time setup fee",
          item_type: 'setup_fee',
          quantity: 1,
          unit_amount_minor: plan.setup_fee_minor
        }
      end
      if plan.price_minor.positive?
        line_items << {
          description: "#{plan.name} #{plan.billing_interval} subscription",
          item_type: 'subscription',
          quantity: 1,
          unit_amount_minor: plan.price_minor
        }
      end

      total = line_items.sum { |item| item[:quantity] * item[:unit_amount_minor] }
      if total.zero?
        next activate_free_plan!(account, plan, email)
      end

      invoice = CandyAI::Invoice.create!(
        account: account,
        billing_plan: plan,
        invoice_number: "CANDY-#{Time.current.strftime('%Y%m%d')}-#{SecureRandom.hex(4).upcase}",
        billing_name_snapshot: billing_name.to_s.first(160).presence || account.name,
        billing_email_snapshot: email,
        currency: plan.currency,
        subtotal_minor: total,
        status: 'issued',
        due_on: Date.current + 14,
        issued_at: Time.current
      )
      line_items.each { |item| invoice.items.create!(item) }
      { invoice: invoice, subscription: nil }
    end
  end

  def self.activate_free_plan!(account, plan, email)
    subscription = CandyAI::AccountSubscription.find_or_initialize_by(account: account)
    starts_at = Time.current
    ends_at = period_end(plan, starts_at)
    subscription.update!(
      billing_plan: plan,
      status: 'active',
      currency: plan.currency,
      price_minor: plan.price_minor,
      billing_interval: plan.billing_interval,
      billing_interval_count: plan.billing_interval_count,
      billing_email: email,
      current_period_starts_at: starts_at,
      current_period_ends_at: ends_at,
      grace_ends_at: nil,
      canceled_at: nil,
      cancel_at_period_end: false
    )
    { invoice: nil, subscription: subscription }
  end
  private_class_method :activate_free_plan!

  def self.period_end(plan, starts_at)
    plan.billing_interval == 'year' ? starts_at.advance(years: plan.billing_interval_count) :
      starts_at.advance(months: plan.billing_interval_count)
  end
  private_class_method :period_end
end
