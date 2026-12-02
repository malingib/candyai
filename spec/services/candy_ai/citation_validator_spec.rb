# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::CitationValidator do
  let(:grounding) do
    <<~SOURCES
      [Source 1: Refund policy]
      Refunds are available within 30 days.

      [Source 2: Shipping policy]
      Shipping takes 3 to 5 business days.
    SOURCES
  end

  it 'accepts citations that match available source labels' do
    result = described_class.validate(
      reply: 'Refunds are available within 30 days. [Source 1]',
      grounding: grounding
    )

    expect(result.valid).to be(true)
    expect(result.invalid_citations).to be_empty
  end

  it 'rejects citations to source labels that were not provided' do
    result = described_class.validate(
      reply: 'Refunds are available within 30 days. [Source 3]',
      grounding: grounding
    )

    expect(result.valid).to be(false)
    expect(result.invalid_citations).to eq(['[Source 3]'])
  end

  it 'rejects malformed source citations' do
    result = described_class.validate(
      reply: 'Refunds are available within 30 days. [Source 1: Refund policy]',
      grounding: grounding
    )

    expect(result.valid).to be(false)
  end

  it 'allows replies without citations' do
    result = described_class.validate(
      reply: 'I can help explain the policy.',
      grounding: grounding
    )

    expect(result.valid).to be(true)
  end
end
