# frozen_string_literal: true

class CandyAI::KnowledgeRetrieval
  Result = Data.define(:document, :score, :content)

  STOP_WORDS = %w[a an and are as at be by from in is it of on or that the this to with].freeze
  MAX_CONTEXT_CHARS = 12_000
  MAX_DOCUMENT_CHARS = 2_000
  RECIPROCAL_RANK_CONSTANT = 60

  def self.search(account:, query:, inbox: nil, limit: 6)
    new(account: account, query: query, inbox: inbox, limit: limit).search
  end

  def initialize(account:, query:, inbox:, limit:)
    @account = account
    @query = query.to_s.downcase
    @inbox = inbox
    @limit = limit.clamp(1, 20)
  end

  def search
    semantic = semantic_search
    lexical = lexical_search
    return lexical if semantic.empty?
    return semantic if lexical.empty?

    reciprocal_rank_fusion(semantic, lexical)
  end

  # Add stable source labels so the model can cite grounded material. The
  # content is explicitly marked as untrusted data by GroundingContext.
  def context
    output = []
    used_chars = 0

    search.each_with_index do |result, index|
      document = result.document
      source_number = index + 1
      source_url = document.source_url.to_s.presence
      excerpt = result.content.to_s.truncate(MAX_DOCUMENT_CHARS)
      entry = "[Source #{source_number}: #{document.title}]"
      entry += "\nURL: #{source_url}" if source_url
      entry += "\n#{excerpt}"
      break if used_chars + entry.length > MAX_CONTEXT_CHARS

      output << entry
      used_chars += entry.length + 2
    end

    output.join("\n\n")
  end

  private

  def semantic_search
    vectorized = searchable_documents.where.not(embedding: nil)
    return [] unless vectorized.exists?

    embedding = CandyAI::KnowledgeEmbedding.generate(@query)
    return [] unless embedding

    compatible = vectorized.where(embedding_model: embedding.fetch(:model))
    return [] unless compatible.exists?

    rank_semantic_documents(compatible, embedding.fetch(:vector))
  rescue StandardError => e
    Rails.logger.warn("[CandyAI] Semantic retrieval unavailable (#{e.class.name})")
    []
  end

  def rank_semantic_documents(documents, vector)
    nearest = CandyAI::KnowledgeDocument.nearest_neighbors(
      :embedding, vector, distance: :cosine
    ).merge(documents).limit(@limit)

    reciprocal_rank(nearest.to_a)
  end

  def lexical_search
    terms = search_terms
    return [] if terms.empty?

    ranked = searchable_documents.includes(:knowledge_chunks).flat_map do |document|
      lexical_results(document, terms)
    end
    ranked.sort_by! { |result| -result.score }
    ranked.uniq! { |result| result.document.id }
    ranked.first(@limit).each_with_index.map do |result, index|
      Result.new(result.document, rank_score(index), result.content)
    end
  end

  def lexical_results(document, terms)
    excerpts = document.knowledge_chunks.sort_by(&:position).map(&:content)
    excerpts = [document.content] if excerpts.empty?
    excerpts.filter_map do |excerpt|
      score = lexical_score(document.title, excerpt, terms)
      Result.new(document, score, excerpt) if score.positive?
    end
  end

  def reciprocal_rank(documents)
    documents.each_with_index.map do |document, index|
      Result.new(document, rank_score(index), document.content)
    end
  end

  def reciprocal_rank_fusion(*ranked_lists)
    scores = Hash.new(0.0)
    results_by_document = {}
    ranked_lists.flatten.each do |result|
      accumulate_rank(result, scores, results_by_document)
    end

    scores.sort_by { |_id, score| -score }.first(@limit).map do |id, score|
      result = results_by_document.fetch(id)
      Result.new(result.document, score, result.content)
    end
  end

  def accumulate_rank(result, scores, results_by_document)
    key = result.document.id
    existing = results_by_document[key]
    if existing.nil? || result.content.to_s.length < existing.content.to_s.length
      results_by_document[key] = result
    end
    scores[key] += result.score
  end

  def rank_score(index)
    1.0 / (RECIPROCAL_RANK_CONSTANT + index + 1)
  end

  def search_terms
    @query.scan(/[[:alnum:]_-]+/).reject do |term|
      term.length < 3 || STOP_WORDS.include?(term)
    end.uniq
  end

  def searchable_documents
    relation = CandyAI::KnowledgeDocument.active.where(account: @account)
    @inbox ? relation.for_inbox(@inbox) : relation
  end

  def lexical_score(document_title, excerpt, terms)
    haystack = "#{document_title} #{excerpt}".downcase
    title = document_title.to_s.downcase
    terms.sum { |term| (title.scan(term).size * 3) + haystack.scan(term).size }
  end
end
