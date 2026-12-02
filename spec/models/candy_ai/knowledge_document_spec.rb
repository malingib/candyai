# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::KnowledgeDocument do
  let(:account) { create(:account) }

  def build_document
    described_class.create!(
      account: account,
      title: 'Refund policy',
      content: 'Refunds are available within seven days.',
      source_type: 'text',
      status: 'active'
    )
  end

  it 'queues embedding generation after creating an active knowledge source' do
    expect { build_document }.to have_enqueued_job(CandyAI::KnowledgeEmbeddingJob)
  end

  it 'invalidates stale vectors and queues a refresh when source content changes' do
    document = build_document
    document.update!(
      embedding: Array.new(CandyAI::KnowledgeEmbedding::DIMENSIONS, 0.01),
      embedding_model: 'text-embedding-3-small',
      embedding_generated_at: Time.current
    )

    expect do
      document.update!(content: 'Refunds are available within fourteen days.')
    end.to have_enqueued_job(CandyAI::KnowledgeEmbeddingJob).with(document.id)

    expect(document.reload.embedding).to be_nil
    expect(document.embedding_model).to be_nil
    expect(document.embedding_generated_at).to be_nil
  end

  it 'does not enqueue embedding generation when a source is archived' do
    document = build_document

    expect do
      document.archive!
    end.not_to have_enqueued_job(CandyAI::KnowledgeEmbeddingJob)
  end

  it 'queues a fresh embedding when an archived source with changed content is reactivated' do
    document = build_document
    document.archive!
    document.update!(content: 'Updated refund policy for archived source.')

    expect do
      document.update!(status: 'active')
    end.to have_enqueued_job(CandyAI::KnowledgeEmbeddingJob).with(document.id)
  end
end
