# frozen_string_literal: true

class CandyAI::BillingMailer < ApplicationMailer
  def payment_overdue
    @invoice = params.fetch(:invoice)
    @subscription = params.fetch(:subscription)
    @billing_url = "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}/app/accounts/#{@invoice.account_id}/settings/billing"

    mail(
      to: @invoice.billing_email_snapshot,
      subject: "Payment due for CandyAI invoice #{@invoice.invoice_number}"
    ) do |format|
      format.text
      format.html { render plain: overdue_message }
    end
  end

  private

  def overdue_message
    <<~HTML
      <p>Your CandyAI invoice <strong>#{ERB::Util.html_escape(@invoice.invoice_number)}</strong> is overdue.</p>
      <p>Outstanding balance: #{ERB::Util.html_escape(@invoice.currency)} #{format_minor(@invoice.balance_minor)}</p>
      <p>Please visit <a href="#{ERB::Util.html_escape(@billing_url)}">billing settings</a> to review the invoice and complete payment.</p>
    HTML
  end

  def format_minor(amount)
    format('%.2f', amount / 100.0)
  end
end
