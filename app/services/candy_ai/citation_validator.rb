# frozen_string_literal: true

class CandyAI::CitationValidator
  Result = Data.define(:valid, :invalid_citations)

  SOURCE_LABEL_PATTERN = /\[\s*Source\b[^\]]*\]/i
  EXACT_CITATION_PATTERN = /\A\[\s*Source\s+(\d+)\s*\]\z/i
  AVAILABLE_SOURCE_PATTERN = /\[Source\s+(\d+):/i

  def self.validate(reply:, grounding:)
    available_sources = grounding.to_s.scan(AVAILABLE_SOURCE_PATTERN).flatten
    citations = reply.to_s.scan(SOURCE_LABEL_PATTERN)
    invalid = citations.reject do |citation|
      match = citation.match(EXACT_CITATION_PATTERN)
      match && available_sources.include?(match[1])
    end

    Result.new(invalid.empty?, invalid)
  end
end
