# frozen_string_literal: true

class Api::V1::Accounts::CandyAiBillingController < Api::V1::Accounts::BaseController
  before_action :authorize_billing

  def show
    subscription = CandyAI::AccountSubscription.includes(:billing_plan).find_by(account: @current_account)
    invoices = CandyAI::Invoice.where(account: @current_account).includes(:items, :payments)
                               .order(issued_at: :desc).limit(36)
    render json: {
      plans: CandyAI::BillingPlan.active.ordered.map { |plan| serialize_plan(plan) },
      subscription: serialize_subscription(subscription),
      invoices: invoices.map { |invoice| serialize_invoice(invoice) }
    }
  end

  def create_invoice
    result = issue_plan_invoice

    render_invoice_result(result)
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    render json: { error: e.message }, status: :unprocessable_entity
  rescue ActiveRecord::RecordNotFound
    render json: { error: 'Billing plan not found' }, status: :not_found
  end

  def checkout
    invoice_id = params.permit(:invoice_id)[:invoice_id]
    invoice = CandyAI::Invoice.where(account: @current_account).find(invoice_id)
    transaction = CandyAI::PreparePaystackCheckout.call(invoice: invoice)
    render json: {
      authorization_url: transaction.authorization_url,
      reference: transaction.reference,
      amount_minor: transaction.amount_minor,
      currency: transaction.currency,
      invoice_number: invoice.invoice_number
    }
  rescue ActiveRecord::RecordNotFound
    render json: { error: 'Invoice not found' }, status: :not_found
  rescue ArgumentError => e
    render json: { error: e.message }, status: :conflict
  rescue CandyAI::PaystackClient::Error => e
    render json: { error: e.message }, status: :bad_gateway
  end

  private

  def render_invoice_result(result)
    return render json: { invoice: serialize_invoice(result[:invoice]) }, status: :created if result[:invoice]

    render json: { subscription: serialize_subscription(result[:subscription]), payment_required: false }
  end

  def issue_plan_invoice
    billing_params = params.permit(:plan_key, :billing_email, :billing_name)
    plan = CandyAI::BillingPlan.active.find_by!(key: billing_params[:plan_key])
    CandyAI::InvoiceIssuer.call(
      account: @current_account,
      plan: plan,
      billing_email: billing_params[:billing_email].presence || current_user.email,
      billing_name: billing_params[:billing_name]
    )
  end

  def authorize_billing
    authorize @current_account, :checkout?
  end

  def serialize_plan(plan)
    {
      key: plan.key,
      name: plan.name,
      description: plan.description,
      currency: plan.currency,
      price_minor: plan.price_minor,
      setup_fee_minor: plan.setup_fee_minor,
      billing_interval: plan.billing_interval,
      billing_interval_count: plan.billing_interval_count,
      entitlements: plan.entitlements
    }
  end

  def serialize_subscription(subscription)
    return unless subscription

    {
      status: subscription.status,
      plan: serialize_plan(subscription.billing_plan),
      billing_email: subscription.billing_email,
      current_period_starts_at: subscription.current_period_starts_at,
      current_period_ends_at: subscription.current_period_ends_at,
      grace_ends_at: subscription.grace_ends_at,
      cancel_at_period_end: subscription.cancel_at_period_end
    }
  end

  def serialize_invoice_items(invoice)
    invoice.items.map do |item|
      {
        description: item.description,
        item_type: item.item_type,
        quantity: item.quantity,
        unit_amount_minor: item.unit_amount_minor,
        line_total_minor: item.line_total_minor
      }
    end
  end

  def serialize_invoice(invoice)
    {
      id: invoice.id,
      invoice_number: invoice.invoice_number,
      currency: invoice.currency,
      subtotal_minor: invoice.subtotal_minor,
      paid_minor: invoice.paid_minor,
      balance_minor: invoice.balance_minor,
      status: invoice.status,
      due_on: invoice.due_on,
      issued_at: invoice.issued_at,
      paid_at: invoice.paid_at,
      items: serialize_invoice_items(invoice)
    }
  end
end
