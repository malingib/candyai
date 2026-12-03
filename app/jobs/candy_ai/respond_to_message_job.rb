# frozen_string_literal: true

class CandyAI::RespondToMessageJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 3

  def perform(message_id)
    message = Message.includes(:conversation, :account, :inbox).find_by(id: message_id)
    return if message.blank? || !eligible_message?(message)

    respond_to_message(message)
  rescue ActiveRecord::RecordNotFound
    nil
  end

  private

  def respond_to_message(message)
    configuration = CandyAI::AccountConfiguration.effective(message.inbox)
    return unless autonomous_enabled?(configuration)
    return if bot_id.blank?

    conversation = message.conversation
    return unless assigned_to_bot?(conversation)
    return unless latest_customer_message?(conversation, message)
    return if response_already_delivered?(conversation, message)

    result = CandyAI::ConversationOrchestrator.process(
      conversation: conversation,
      message: message
    )
    handle_result(message, result)
  end

  def handle_result(message, result)
    case result.status
    when :reply
      deliver_response(message, result.reply) if result.reply.present?
    when :handoff
      handoff_to_human(message, result)
    when :assist
      Rails.logger.debug do
        [
          '[CandyAI] assist result requires agent suggestion UI',
          "conversation_id=#{message.conversation_id}"
        ].join(' ')
      end
    end
  end

  def deliver_response(message, content)
    conversation = message.conversation

    conversation.with_lock do
      next false unless assigned_to_bot?(conversation)
      next false unless latest_customer_message?(conversation, message)
      next false if response_already_delivered?(conversation, message)

      create_bot_message(conversation, message, content, 'reply')
      true
    end
  end

  def handoff_to_human(message, result)
    conversation = message.conversation
    completed = conversation.with_lock do
      next false unless handoff_allowed?(conversation, message)

      conversation.waiting_since ||= Time.current
      conversation.ai_assignee = nil
      conversation.status = :open
      conversation.save!

      create_bot_message(conversation, message, result.reply, 'handoff') if result.reply.present?
      true
    end

    return unless completed

    conversation.dispatch_bot_handoff_event
    record_handoff_usage(message, result.reason)
    log_handoff(conversation, result)
  end

  def handoff_allowed?(conversation, message)
    conversation.pending? && assigned_to_bot?(conversation) &&
      latest_customer_message?(conversation, message) && !response_already_delivered?(conversation, message)
  end

  def create_bot_message(conversation, source_message, content, response_kind)
    Messages::MessageBuilder.new(
      nil,
      conversation,
      {
        message_type: 'outgoing',
        content: content,
        content_type: 'text',
        sender_type: 'AgentBot',
        sender_id: bot_id,
        source_id: response_source_id(source_message),
        preserve_waiting_since: response_kind == 'handoff',
        content_attributes: {
          'candy_ai_source_message_id' => source_message.id,
          'candy_ai_response_kind' => response_kind
        }
      }
    ).perform
  end

  def response_source_id(source_message)
    "candyai:response:#{source_message.id}"
  end

  def log_handoff(conversation, result)
    Rails.logger.info do
      [
        "[CandyAI] handoff completed reason=#{result.reason}",
        "conversation_id=#{conversation.id}"
      ].join(' ')
    end
  end

  def record_handoff_usage(message, reason)
    CandyAI::UsageRecorder.record!(
      account: message.account,
      conversation: message.conversation,
      idempotency_key: "handoff:#{message.conversation_id}:#{message.id}",
      event_type: 'handoff',
      metadata: { 'reason' => reason.to_s }
    )
  rescue StandardError => e
    Rails.logger.warn("[CandyAI] Handoff usage recording failed (#{e.class.name})")
  end

  def autonomous_enabled?(configuration)
    configuration['enabled'] == true && configuration['mode'] == 'autonomous'
  end

  def eligible_message?(message)
    message.incoming? && !message.private? && message.content_for_llm.present? &&
      message.conversation.present? && message.inbox.present?
  end

  def bot_id
    @bot_id ||= Integer(ENV.fetch('CANDYAI_AGENT_BOT_ID', nil), 10)
  rescue ArgumentError, TypeError
    nil
  end

  def assigned_to_bot?(conversation)
    conversation.ai_assignee_type == 'AgentBot' && conversation.assignee_agent_bot_id == bot_id
  end

  def latest_customer_message?(conversation, message)
    latest_message_id = conversation.messages
                                    .where(message_type: 'incoming', private: false)
                                    .reorder(created_at: :desc, id: :desc)
                                    .limit(1)
                                    .pick(:id)
    latest_message_id == message.id
  end

  def response_already_delivered?(conversation, message)
    responses = conversation.messages.where(
      message_type: 'outgoing',
      sender_type: 'AgentBot',
      sender_id: bot_id
    )

    responses.where(source_id: response_source_id(message))
             .or(responses.where("content_attributes::jsonb ->> 'candy_ai_source_message_id' = ?", message.id.to_s))
             .exists?
  end
end
