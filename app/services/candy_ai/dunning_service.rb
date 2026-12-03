# frozen_string_literal: true

class CandyAI::DunningService
  def self.call(now: Time.current)
    CandyAI::Invoice.where(status: 'issued').where('due_on < ?', now.to_date).find_each do |invoice|
      process_invoice(invoice, now)
    end
  end

  def self.process_invoice(invoice, now)
    invoice.with_lock do
      invoice.reload
      next unless invoice.status == 'issued' && invoice.balance_minor.positive?

      subscription = CandyAI::AccountSubscription.find_by(account_id: invoice.account_id)
      if subscription
        mark_past_due(subscription, invoice, now)
        suspend_if_grace_expired(subscription, now)
      end
      notify_if_due(invoice, subscription, now)
    end
  end
  private_class_method :process_invoice

  def self.mark_past_due(subscription, invoice, _now)
    return if subscription.status.in?(%w[suspended canceled])

    attributes = { status: 'past_due' }
    grace_days = configured_grace_days
    attributes[:grace_ends_at] = invoice.due_on.in_time_zone.end_of_day + grace_days.days if grace_days && subscription.grace_ends_at.nil?
    subscription.update!(attributes) if subscription.status.in?(%w[active pending]) || attributes[:grace_ends_at]
  end
  private_class_method :mark_past_due

  def self.suspend_if_grace_expired(subscription, now)
    return unless subscription.grace_ends_at && subscription.grace_ends_at <= now
    return if subscription.status.in?(%w[suspended canceled])

    subscription.update!(status: 'suspended')
  end
  private_class_method :suspend_if_grace_expired

  def self.notify_if_due(invoice, _subscription, now)
    interval = reminder_interval
    return if invoice.last_dunning_notice_at && invoice.last_dunning_notice_at > now - interval
    return unless smtp_configured?

    CandyAI::BillingMailer.with(invoice: invoice).payment_overdue.deliver_later
    invoice.update!(
      last_dunning_notice_at: now,
      dunning_notice_count: invoice.dunning_notice_count + 1
    )
  rescue *ExceptionList::SMTP_EXCEPTIONS => e
    Rails.logger.warn("CandyAI billing notice delivery failed for invoice #{invoice.id}: #{e.class}")
  end
  private_class_method :notify_if_due

  def self.configured_grace_days
    value = ENV.fetch('CANDYAI_BILLING_GRACE_PERIOD_DAYS', nil)
    return if value.blank?

    days = Integer(value, 10)
    raise ArgumentError, 'CANDYAI_BILLING_GRACE_PERIOD_DAYS must be between 1 and 90' unless days.between?(1, 90)

    days
  rescue ArgumentError
    raise ArgumentError, 'CANDYAI_BILLING_GRACE_PERIOD_DAYS must be an integer between 1 and 90'
  end
  private_class_method :configured_grace_days

  def self.reminder_interval
    hours = Integer(ENV.fetch('CANDYAI_DUNNING_REMINDER_INTERVAL_HOURS', '24'), 10)
    raise ArgumentError, 'CANDYAI_DUNNING_REMINDER_INTERVAL_HOURS must be between 1 and 720' unless hours.between?(1, 720)

    hours.hours
  rescue ArgumentError
    raise ArgumentError, 'CANDYAI_DUNNING_REMINDER_INTERVAL_HOURS must be an integer between 1 and 720'
  end
  private_class_method :reminder_interval

  def self.smtp_configured?
    ENV['SMTP_ADDRESS'].present? || Rails.env.development?
  end
  private_class_method :smtp_configured?
end
