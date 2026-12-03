# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::PaystackClient do
  subject(:client) { described_class.new(secret_key: 'sk_test_candyai_secret') }

  describe 'mode guard' do
    it 'rejects live credentials unless the platform explicitly enables live mode' do
      ClimateControl.modify(PAYSTACK_LIVE_MODE_ENABLED: nil) do
        expect { described_class.new(secret_key: 'sk_live_candyai_secret') }
          .to raise_error(CandyAI::PaystackClient::Error, 'Paystack live mode is disabled')
      end
    end

    it 'allows test credentials without a live-mode override' do
      ClimateControl.modify(PAYSTACK_LIVE_MODE_ENABLED: nil) do
        expect(described_class.new(secret_key: 'sk_test_candyai_secret').test_mode?).to be(true)
      end
    end
  end

  describe '#initialize_transaction' do
    it 'initializes a server-priced KES checkout and returns the hosted URL' do
      stub_request(:post, 'https://api.paystack.co/transaction/initialize')
        .with(
          headers: { 'Authorization' => 'Bearer sk_test_candyai_secret' },
          body: hash_including(
            'email' => 'billing@example.com',
            'amount' => 250_000,
            'currency' => 'KES',
            'reference' => 'CANDYAI-invoice-123'
          )
        )
        .to_return(
          status: 200,
          body: {
            status: true,
            data: {
              authorization_url: 'https://checkout.paystack.com/example',
              access_code: 'access_example',
              reference: 'CANDYAI-invoice-123'
            }
          }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      result = client.initialize_transaction(
        {
          email: 'Billing@example.com',
          amount_minor: 250_000,
          currency: 'kes',
          reference: 'CANDYAI-invoice-123',
          metadata: { invoice_id: '123' }
        }
      )

      expect(result['authorization_url']).to eq('https://checkout.paystack.com/example')
    end

    it 'rejects client-controlled invalid amounts and metadata' do
      expect do
        client.initialize_transaction(
          email: 'billing@example.com', amount_minor: '250000', currency: 'KES',
          reference: 'CANDYAI-invoice-123'
        )
      end.to raise_error(CandyAI::PaystackClient::Error, 'Amount must be a positive integer in minor units')

      expect do
        client.initialize_transaction(
          email: 'billing@example.com', amount_minor: 250_000, currency: 'KES',
          reference: 'CANDYAI-invoice-123', metadata: { payload: 'x' * (16.kilobytes + 1) }
        )
      end.to raise_error(CandyAI::PaystackClient::Error, 'Metadata is too large')
    end

    it 'fails closed when Paystack returns an unsuccessful response' do
      stub_request(:post, 'https://api.paystack.co/transaction/initialize')
        .to_return(status: 400, body: { status: false, message: 'Invalid amount' }.to_json)

      expect do
        client.initialize_transaction(
          email: 'billing@example.com', amount_minor: 250_000, currency: 'KES',
          reference: 'CANDYAI-invoice-123'
        )
      end.to raise_error(CandyAI::PaystackClient::Error, 'Invalid amount')
    end
  end

  describe '#verify_transaction' do
    it 'verifies a transaction server-side by its reference' do
      stub_request(:get, 'https://api.paystack.co/transaction/verify/CANDYAI-invoice-123')
        .with(headers: { 'Authorization' => 'Bearer sk_test_candyai_secret' })
        .to_return(status: 200, body: { status: true, data: { status: 'success' } }.to_json)

      expect(client.verify_transaction('CANDYAI-invoice-123')['status']).to eq('success')
    end

    it 'rejects malformed references before making a request' do
      expect { client.verify_transaction('../transactions') }
        .to raise_error(CandyAI::PaystackClient::Error, 'Invalid Paystack reference')
    end
  end
end
