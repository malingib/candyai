# frozen_string_literal: true

class CandyAI::ProcessBillingDunningJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    CandyAI::DunningService.call
  end
end
