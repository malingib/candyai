# frozen_string_literal: true

class CandyAI::BillingMailer < ApplicationMailer
  def payment_overdue
    @invoice = params.fetch(:invoice)
    @billing_url = "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}/app/accounts/#{@invoice.account_id}/settings/billing"

    mail(
      to: @invoice.billing_email_snapshot,
      subject: "Payment due for CandyAI invoice #{@invoice.invoice_number}"
    )
  end
end
