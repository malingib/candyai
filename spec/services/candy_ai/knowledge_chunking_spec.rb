# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CandyAI::KnowledgeChunking do
  describe '.split' do
    it 'returns no chunks for blank content' do
      expect(described_class.split(" \n ")).to be_empty
    end

    it 'keeps short content in one chunk with exact source offsets' do
      expect(described_class.split('  Refund policy  ')).to eq(
        [{ start_offset: 2, end_offset: 14, content: 'Refund policy' }]
      )
    end

    it 'bounds long chunks and overlaps adjacent chunks' do
      content = Array.new(500) { |index| "word#{index}" }.join(' ')
      chunks = described_class.split(content)

      expect(chunks.length).to be > 1
      expect(chunks.all? { |chunk| chunk[:content].length <= described_class::CHUNK_CHARS }).to be(true)
      expect(chunks.each_cons(2).all? { |left, right| left[:end_offset] > right[:start_offset] }).to be(true)
      expect(chunks.first[:start_offset]).to eq(0)
      expect(chunks.last[:end_offset]).to eq(content.length)
    end
  end

  describe '.refresh!' do
    let(:document) do
      CandyAI::KnowledgeDocument.create!(
        account: create(:account),
        title: 'Shipping policy',
        content: 'Packages ship within two business days.'
      )
    end

    it 'persists ordered chunks and replaces stale chunks on refresh' do
      described_class.refresh!(document)
      expect(document.knowledge_chunks.order(:position).pluck(:content)).to eq([document.content])

      document.update_column(:content, 'Updated delivery terms.')
      described_class.refresh!(document)

      expect(document.knowledge_chunks.order(:position).pluck(:content)).to eq(['Updated delivery terms.'])
    end
  end
end
