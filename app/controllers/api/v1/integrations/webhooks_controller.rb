class Api::V1::Integrations::WebhooksController < ApplicationController
  def create
    builder = Integrations::Slack::IncomingMessageBuilder.new(permitted_params)
    response = builder.perform
    render json: response
  end

  private

  def permitted_params
    params.permit(
      :type, :token, :challenge, :team_id, :enterprise_id, :api_app_id, :event_id, :event_time,
      :event_context, :is_ext_shared_channel,
      event: {},
      authorizations: [:enterprise_id, :team_id, :user_id, :is_bot, :is_enterprise_install]
    )
  end
end
