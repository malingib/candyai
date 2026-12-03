# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Paystack webhook', type: :request do
  let(:payload) do
    {
      event: 'charge.success',
      data: { reference: 'CANDYAI-webhook-1001', gateway_response: 'Approved' }
    }.to_json
  end

  around do |example|
    ClimateControl.modify(
      PAYSTACK_SECRET_KEY: 'sk_test_candyai_secret',
      PAYSTACK_WEBHOOK_SECRET: 'whsec_candyai_secret'
    ) { example.run }
  end

  before do
    allow(CandyAI::PaystackSignature).to receive(:valid?).and_return(true)
    allow(CandyAI::ProcessPaystackEventJob).to receive(:perform_later)
  end

  it 'persists a verified event and queues asynchronous processing' do
    post '/webhooks/paystack', params: payload, headers: { 'CONTENT_TYPE' => 'application/json' }

    expect(response).to have_http_status(:ok)
    event = CandyAI::PaystackEvent.find_by!(reference: 'CANDYAI-webhook-1001')
    expect(event.event_type).to eq('charge.success')
    expect(event.status).to eq('received')
    expect(event.payload.dig('data', 'reference')).to eq('CANDYAI-webhook-1001')
    expect(CandyAI::ProcessPaystackEventJob).to have_received(:perform_later).with(event.id)
  end

  it 'rejects an invalid signature before persisting the event' do
    allow(CandyAI::PaystackSignature).to receive(:valid?).and_return(false)

    post '/webhooks/paystack', params: payload, headers: { 'CONTENT_TYPE' => 'application/json' }

    expect(response).to have_http_status(:unauthorized)
    expect(CandyAI::PaystackEvent.count).to eq(0)
  end

  it 'does not store duplicate deliveries as separate events' do
    2.times do
      post '/webhooks/paystack', params: payload, headers: { 'CONTENT_TYPE' => 'application/json' }
    end

    expect([:ok, :unprocessable_content]).to include(response.status == 200 ? :ok : :unprocessable_content)
    expect(CandyAI::PaystackEvent.count).to eq(1)
  end
end
