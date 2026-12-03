# frozen_string_literal: true

class CandyAI::PreparePaystackCheckout
  INITIALIZATION_TIMEOUT = 5.minutes

  def self.call(invoice:)
    transaction, reused = reserve_checkout(invoice)
    return transaction if reused

    initialize_checkout(transaction, invoice)
  rescue CandyAI::PaystackClient::Error => e
    transaction&.update(status: 'failed', failure_reason: e.message.first(300))
    raise
  end

  def self.reserve_checkout(invoice)
    reused = false
    transaction = invoice.with_lock { reserve_or_reuse(invoice) }
    reused = transaction.authorization_url.present?
    [transaction, reused]
  end
  private_class_method :reserve_checkout

  def self.reserve_or_reuse(invoice)
    validate_invoice!(invoice)
    existing = invoice.paystack_transactions.open.order(created_at: :desc).first
    return handle_existing_checkout(existing, invoice) if existing

    create_checkout_transaction(invoice)
  end
  private_class_method :reserve_or_reuse

  def self.handle_existing_checkout(existing, invoice)
    expire_checkout_if_timed_out(existing)
    return create_checkout_transaction(invoice) if existing.status == 'failed'

    reuse_or_reject(existing, invoice)
  end
  private_class_method :handle_existing_checkout

  def self.expire_checkout_if_timed_out(existing)
    return unless timed_out?(existing)

    existing.update!(status: 'failed', failure_reason: 'Checkout initialization timed out')
  end
  private_class_method :expire_checkout_if_timed_out

  def self.create_checkout_transaction(invoice)
    invoice.paystack_transactions.create!(
      account: invoice.account,
      reference: "CANDYAI-#{SecureRandom.uuid}",
      amount_minor: invoice.balance_minor,
      currency: invoice.currency,
      customer_email: invoice.billing_email_snapshot,
      status: 'initializing'
    )
  end
  private_class_method :create_checkout_transaction

  def self.validate_invoice!(invoice)
    raise ArgumentError, 'invoice is not payable' unless invoice.status == 'issued'
    raise ArgumentError, 'invoice has already been settled' unless invoice.balance_minor.positive?
  end
  private_class_method :validate_invoice!

  def self.timed_out?(transaction)
    transaction.status == 'initializing' && transaction.created_at < INITIALIZATION_TIMEOUT.ago
  end
  private_class_method :timed_out?

  def self.reuse_or_reject(transaction, invoice)
    if transaction.amount_minor != invoice.balance_minor || transaction.currency != invoice.currency
      raise ArgumentError, 'an earlier checkout needs reconciliation'
    end
    return transaction if transaction.authorization_url.present?

    raise ArgumentError, 'checkout is still being initialized'
  end
  private_class_method :reuse_or_reject

  def self.initialize_checkout(transaction, invoice)
    response = initialize_provider_checkout(transaction, invoice)
    persist_checkout_response(transaction, response)
  end
  private_class_method :initialize_checkout

  def self.initialize_provider_checkout(transaction, invoice)
    CandyAI::PaystackClient.new.initialize_transaction(
      email: transaction.customer_email,
      amount_minor: transaction.amount_minor,
      currency: transaction.currency,
      reference: transaction.reference,
      callback_url: ENV['PAYSTACK_CALLBACK_URL'].presence,
      metadata: checkout_metadata(transaction, invoice)
    )
  end
  private_class_method :initialize_provider_checkout

  def self.checkout_metadata(transaction, invoice)
    {
      product: 'candyai',
      account_id: transaction.account_id,
      invoice_id: invoice.id,
      invoice_number: invoice.invoice_number
    }
  end
  private_class_method :checkout_metadata

  def self.persist_checkout_response(transaction, response)
    transaction.update!(
      status: 'pending',
      authorization_url: response.fetch('authorization_url'),
      access_code: response['access_code'],
      gateway_response: { initialized: true }
    )
    transaction
  end
  private_class_method :persist_checkout_response
end
