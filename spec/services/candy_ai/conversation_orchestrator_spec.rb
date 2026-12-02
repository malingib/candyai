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
  describe 'citation validation' do
    let(:message) do
      create(
        :message,
        conversation: conversation,
        account: account,
        message_type: :incoming,
        content: 'What is your refund policy?'
      )
    end

    let(:grounding) { "[Source 1: Refund policy] Refunds are available within 30 days." }

    before do
      allow(CandyAI::GroundingContext).to receive(:for).and_return(grounding)
    end

    it 'allows citations that match a supplied source label' do
      allow_any_instance_of(described_class).to receive(:generate_reply).and_return(
        'Refunds are available within 30 days. [Source 1]'
      )

      result = described_class.process(conversation: conversation, message: message)

      expect(result.status).to eq(:reply)
      expect(result.reply).to include('[Source 1]')
    end

    it 'hands off when the reply cites a source that was not supplied' do
      allow_any_instance_of(described_class).to receive(:generate_reply).and_return(
        'Refunds are available within 30 days. [Source 2]'
      )

      result = described_class.process(conversation: conversation, message: message)

      expect(result.status).to eq(:handoff)
      expect(result.reason).to eq('invalid_citation')
    end

    it 'skips safely when an invalid citation is generated and handoff is disabled' do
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
      allow_any_instance_of(described_class).to receive(:generate_reply).and_return(
        'Refunds are available within 30 days. [Source 2]'
      )

      result = described_class.process(conversation: conversation, message: message)

      expect(result.status).to eq(:skipped)
      expect(result.reason).to eq('invalid_citation')
    end

    it 'does not require a citation when the reply makes no source claim' do
      allow_any_instance_of(described_class).to receive(:generate_reply).and_return(
        'I can help explain the policy details.'
      )

      result = described_class.process(conversation: conversation, message: message)

      expect(result.status).to eq(:reply)
    end
  end

end
