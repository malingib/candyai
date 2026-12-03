# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::KnowledgeEmbedding do
  describe '.generate' do
    it 'does not call the provider for blank input' do
      expect(described_class).not_to receive(:request_embedding)

      expect(described_class.generate(" \n ")).to be_nil
    end

    it 'falls back when no API key is configured' do
      ClimateControl.modify(CANDYAI_AI_API_KEY: nil) do
        expect(described_class).not_to receive(:request_embedding)

        expect(described_class.generate('refund policy')).to be_nil
      end
    end
  end

  describe '.normalize_embedding' do
    it 'accepts a correctly sized numeric vector and preserves the provider model' do
      vector = Array.new(described_class::DIMENSIONS, 0.25)
      payload = { 'data' => [{ 'embedding' => vector }], 'model' => 'provider-model' }

      result = described_class.send(:normalize_embedding, payload, 'fallback-model')

      expect(result).to eq(vector: vector, model: 'provider-model')
    end

    it 'rejects vectors with the wrong dimensions' do
      payload = { 'data' => [{ 'embedding' => [0.1, 0.2] }], 'model' => 'provider-model' }

      expect(described_class.send(:normalize_embedding, payload, 'fallback-model')).to be_nil
    end

    it 'rejects vectors containing non-numeric values' do
      vector = Array.new(described_class::DIMENSIONS, 0.25)
      vector[10] = 'not-a-number'
      payload = { 'data' => [{ 'embedding' => vector }], 'model' => 'provider-model' }

      expect(described_class.send(:normalize_embedding, payload, 'fallback-model')).to be_nil
    end
  end

  describe '.embeddings_uri' do
    it 'appends the embeddings path while preserving the configured API prefix' do
      ClimateControl.modify(CANDYAI_AI_BASE_URL: 'https://example.test/v1') do
        expect(described_class.send(:embeddings_uri).to_s).to eq('https://example.test/v1/embeddings')
      end
    end

    it 'rejects endpoints containing embedded credentials' do
      ClimateControl.modify(CANDYAI_AI_BASE_URL: 'https://user:password@example.test/v1') do
        expect { described_class.send(:embeddings_uri) }.to raise_error(ArgumentError)
      end
    end
  end
end
