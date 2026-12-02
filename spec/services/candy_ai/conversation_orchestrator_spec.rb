# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::ConversationOrchestrator do
  let(:account) do
    create(
      :account,
      settings: {
        'candy_ai' => { 'enabled' => true, 'provider' => 'openai', 'model' => 'test' }
      }
    )
  end
  let(:inbox) do
    create(:inbox, account: account, candy_ai_settings: { 'enabled' => true, 'mode' => 'autonomous' })
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:message) do
    create(
      :message,
      conversation: conversation,
      account: account,
      message_type: :incoming,
      content: 'I need a human agent'
    )
  end

  it 'hands off when the customer explicitly requests a human' do
    result = described_class.process(conversation: conversation, message: message)

    expect(result.status).to eq(:handoff)
    expect(result.reason).to eq('customer_requested_human')
  end

  describe 'when no grounding is available' do
    let(:message) do
      create(
        :message,
        conversation: conversation,
        account: account,
        message_type: :incoming,
        content: 'What is your refund policy?'
      )
    end

    before do
      allow(CandyAI::GroundingContext).to receive(:for).and_return('')
    end

    it 'hands off instead of generating an unsupported autonomous answer' do
      expect(CandyAI::LlmGateway).not_to receive(:complete)

      result = described_class.process(conversation: conversation, message: message)

      expect(result.status).to eq(:handoff)
      expect(result.reason).to eq('no_grounding')
    end

    it 'skips safely when human handoff is disabled' do
      allow(CandyAI::AccountConfiguration).to receive(:effective).with(inbox).and_return(
        {
          'enabled' => true,
          'mode' => 'autonomous',
          'provider' => 'openai',
          'model' => 'test',
          'system_prompt' => nil,
          'temperature' => 0.2,
          'max_tokens' => 800,
          'handoff_enabled' => false,
          'handoff_message' => 'I will connect you with a human agent.'
        }
      )
      expect(CandyAI::LlmGateway).not_to receive(:complete)

      result = described_class.process(conversation: conversation, message: message)

      expect(result.status).to eq(:skipped)
      expect(result.reason).to eq('no_grounding')
    end
  end
end
