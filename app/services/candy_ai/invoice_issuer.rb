# frozen_string_literal: true

class CandyAI::InvoiceIssuer
  def self.call(account:, plan:, billing_email:, billing_name: nil)
    validate_plan!(plan)
    email = normalize_email(billing_email)
    account.with_lock { issue_invoice(account, plan, email, billing_name) }
  end

  def self.validate_plan!(plan)
    raise ArgumentError, 'billing plan is not available' unless plan.active?
  end
  private_class_method :validate_plan!

  def self.normalize_email(value)
    email = value.to_s.strip.downcase
    raise ArgumentError, 'a valid billing email is required' unless email.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)

    email
  end
  private_class_method :normalize_email

  def self.issue_invoice(account, plan, email, billing_name)
    existing = CandyAI::Invoice.where(account: account, status: 'issued').order(:issued_at).first
    return reuse_invoice(existing, plan) if existing

    items = build_line_items(account, plan)
    total = items.sum { |item| item[:quantity] * item[:unit_amount_minor] }
    return activate_free_plan!(account, plan, email) if total.zero?

    create_invoice(account, plan, email, billing_name, items, total)
  end
  private_class_method :issue_invoice

  def self.reuse_invoice(invoice, plan)
    return { invoice: invoice, subscription: nil } if invoice.billing_plan_id == plan.id

    raise ArgumentError, 'an unpaid invoice already exists for this account'
  end
  private_class_method :reuse_invoice

  def self.build_line_items(account, plan)
    items = []
    if plan.setup_fee_minor.positive? && !setup_fee_paid?(account)
      items << {
        description: "#{plan.name} one-time setup fee",
        item_type: 'setup_fee',
        quantity: 1,
        unit_amount_minor: plan.setup_fee_minor
      }
    end
    if plan.price_minor.positive?
      items << {
        description: "#{plan.name} #{plan.billing_interval} subscription",
        item_type: 'subscription',
        quantity: 1,
        unit_amount_minor: plan.price_minor
      }
    end
    items
  end
  private_class_method :build_line_items

  def self.setup_fee_paid?(account)
    CandyAI::Invoice.joins(:items, :payments)
                    .where(
                      account: account,
                      status: 'paid',
                      candy_ai_invoice_payments: { reversed_at: nil },
                      candy_ai_invoice_items: { item_type: 'setup_fee' }
                    ).exists?
  end
  private_class_method :setup_fee_paid?

  def self.create_invoice(account, plan, email, billing_name, items, total)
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
    items.each { |item| invoice.items.create!(item) }
    { invoice: invoice, subscription: nil }
  end
  private_class_method :create_invoice

  def self.activate_free_plan!(account, plan, email)
    subscription = CandyAI::AccountSubscription.find_or_initialize_by(account: account)
    starts_at = Time.current
    subscription.update!(
      billing_plan: plan,
      status: 'active',
      currency: plan.currency,
      price_minor: plan.price_minor,
      billing_interval: plan.billing_interval,
      billing_interval_count: plan.billing_interval_count,
      billing_email: email,
      current_period_starts_at: starts_at,
      current_period_ends_at: period_end(plan, starts_at),
      grace_ends_at: nil,
      canceled_at: nil,
      cancel_at_period_end: false
    )
    { invoice: nil, subscription: subscription }
  end
  private_class_method :activate_free_plan!

  def self.period_end(plan, starts_at)
    return starts_at.advance(years: plan.billing_interval_count) if plan.billing_interval == 'year'

    starts_at.advance(months: plan.billing_interval_count)
  end
  private_class_method :period_end
end
