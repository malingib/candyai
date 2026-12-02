# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::RespondToMessageJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:bot) { create(:agent_bot, account: account) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, status: :pending).tap do |record|
      record.update!(ai_assignee: bot)
    end
  end
  let(:message) do
    create(
      :message,
      conversation: conversation,
      account: account,
      inbox: inbox,
      message_type: :incoming,
      private: false,
      content: 'What is your refund policy?'
    )
  end
  let(:configuration) do
    {
      'enabled' => true,
      'mode' => 'autonomous',
      'provider' => 'openai',
      'model' => 'test',
      'handoff_enabled' => true,
      'handoff_message' => 'I will connect you with a human agent.'
    }
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CANDYAI_AGENT_BOT_ID').and_return(bot.id.to_s)
    allow(CandyAI::AccountConfiguration).to receive(:effective).with(inbox).and_return(configuration)
  end

  def bot_messages
    conversation.messages.where(sender_type: 'AgentBot', sender_id: bot.id)
  end

  it 'delivers a reply once for the triggering customer message' do
    allow(CandyAI::ConversationOrchestrator).to receive(:process).and_return(
      CandyAI::ConversationOrchestrator::Result.new(:reply, 'Refunds are available within 30 days.', 'autonomous', {})
    )

    expect { described_class.perform_now(message.id) }.to change { bot_messages.count }.by(1)
    described_class.perform_now(message.id)

    response = bot_messages.sole
    expect(response.content).to eq('Refunds are available within 30 days.')
    expect(response.content_attributes).to include(
      'candy_ai_source_message_id' => message.id,
      'candy_ai_response_kind' => 'reply'
    )
  end

  it 'does not generate a reply for an older message after a newer customer message arrives' do
    stale_message = message
    newer_message = create(
      :message,
      conversation: conversation,
      account: account,
      inbox: inbox,
      message_type: :incoming,
      private: false,
      content: 'I have another question.'
    )
    newer_message.update_column(:created_at, stale_message.created_at + 1.second)

    expect(CandyAI::ConversationOrchestrator).not_to receive(:process)

    described_class.perform_now(stale_message.id)

    expect(bot_messages).to be_empty
  end

  it 'opens the conversation, removes the bot assignment and records a handoff once' do
    result = CandyAI::ConversationOrchestrator::Result.new(
      :handoff,
      configuration['handoff_message'],
      'no_grounding',
      {}
    )
    allow(CandyAI::ConversationOrchestrator).to receive(:process).and_return(result)
    expect(conversation).to receive(:dispatch_bot_handoff_event).once.and_call_original

    described_class.perform_now(message.id)
    described_class.perform_now(message.id)

    expect(conversation.reload).to be_open
    expect(conversation.ai_assignee).to be_nil
    expect(conversation.waiting_since).to be_present
    expect(bot_messages.count).to eq(1)
    expect(bot_messages.sole).to have_attributes(
      content: configuration['handoff_message'],
      private: false
    )
    expect(CandyAI::UsageEvent.where(idempotency_key: "handoff:#{conversation.id}:#{message.id}").count).to eq(1)
  end

  it 'does not act on a conversation that has been assigned away from the bot' do
    user = create(:user, account: account)
    conversation.update!(assignee: user)

    expect(CandyAI::ConversationOrchestrator).not_to receive(:process)

    described_class.perform_now(message.id)

    expect(bot_messages).to be_empty
  end
end
