# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::ProcessBillingDunningJob do
  it 'runs the CandyAI dunning service' do
    expect(CandyAI::DunningService).to receive(:call)

    described_class.perform_now
  end
end
