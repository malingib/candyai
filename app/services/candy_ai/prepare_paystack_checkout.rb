# frozen_string_literal: true

class CandyAI::PreparePaystackCheckout
  INITIALIZATION_TIMEOUT = 5.minutes

  def self.call(invoice:)
    transaction = nil
    reused = false

    invoice.with_lock do
      invoice.reload
      raise ArgumentError, 'invoice is not payable' unless invoice.status == 'issued'

      balance = invoice.balance_minor
      raise ArgumentError, 'invoice has already been settled' unless balance.positive?

      existing = invoice.paystack_transactions.open.order(created_at: :desc).first
      if existing
        if existing.status == 'initializing' && existing.created_at < INITIALIZATION_TIMEOUT.ago
          existing.update!(status: 'failed', failure_reason: 'Checkout initialization timed out')
        elsif existing.amount_minor != balance || existing.currency != invoice.currency
          raise ArgumentError, 'an earlier checkout needs reconciliation'
        elsif existing.authorization_url.present?
          transaction = existing
          reused = true
          next
        else
          raise ArgumentError, 'checkout is still being initialized'
        end
      end

      transaction = invoice.paystack_transactions.create!(
        account: invoice.account,
        reference: "CANDYAI-#{SecureRandom.uuid}",
        amount_minor: balance,
        currency: invoice.currency,
        customer_email: invoice.billing_email_snapshot,
        status: 'initializing'
      )
    end

    return transaction if reused

    response = CandyAI::PaystackClient.new.initialize_transaction(
      email: transaction.customer_email,
      amount_minor: transaction.amount_minor,
      currency: transaction.currency,
      reference: transaction.reference,
      callback_url: ENV['PAYSTACK_CALLBACK_URL'].presence,
      metadata: {
        product: 'candyai',
        account_id: transaction.account_id,
        invoice_id: invoice.id,
        invoice_number: invoice.invoice_number
      }
    )

    transaction.update!(
      status: 'pending',
      authorization_url: response.fetch('authorization_url'),
      access_code: response['access_code'],
      gateway_response: { initialized: true }
    )
    transaction
  rescue CandyAI::PaystackClient::Error => e
    transaction&.update(status: 'failed', failure_reason: e.message.first(300))
    raise
  end
end
