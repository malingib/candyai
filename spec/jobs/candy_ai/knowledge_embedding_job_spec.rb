# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::KnowledgeEmbeddingJob, type: :job do
  let(:account) { create(:account) }
  let(:document) do
    CandyAI::KnowledgeDocument.create!(
      account: account,
      title: 'Refund policy',
      content: 'Refunds are available within seven days.',
      source_type: 'text',
      status: 'active'
    )
  end
  let(:vector) { Array.new(CandyAI::KnowledgeEmbedding::DIMENSIONS, 0.01) }
  let(:result) { { vector: vector, model: 'test-embeddings' } }

  it 'persists the embedding for an unchanged active source' do
    allow(CandyAI::KnowledgeEmbedding).to receive(:generate).and_return(result)

    described_class.perform_now(document.id)

    expect(document.reload.embedding).to eq(vector)
    expect(document.embedding_model).to eq('test-embeddings')
    expect(document.embedding_generated_at).to be_present
  end

  it 'discards an embedding if the source changes during generation' do
    allow(CandyAI::KnowledgeEmbedding).to receive(:generate) do
      document.update!(content: 'Updated refund policy content.')
      result
    end

    described_class.perform_now(document.id)

    expect(document.reload.embedding).to be_nil
    expect(document.embedding_model).to be_nil
  end

  it 'does not persist an embedding if the source is archived during generation' do
    allow(CandyAI::KnowledgeEmbedding).to receive(:generate) do
      document.archive!
      result
    end

    described_class.perform_now(document.id)

    expect(document.reload.status).to eq('archived')
    expect(document.embedding).to be_nil
  end

  it 'does not call the provider for an already archived source' do
    document.archive!
    expect(CandyAI::KnowledgeEmbedding).not_to receive(:generate)

    described_class.perform_now(document.id)
  end
end
