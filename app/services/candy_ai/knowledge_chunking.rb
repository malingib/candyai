# frozen_string_literal: true

# Creates deterministic, overlapping excerpts for retrieval without replacing
# the canonical source text stored on KnowledgeDocument.
class CandyAI::KnowledgeChunking
  CHUNK_CHARS = 1_200
  OVERLAP_CHARS = 150

  def self.refresh!(document)
    chunks = split(document.content.to_s)
    now = Time.current

    document.class.transaction do
      document.knowledge_chunks.delete_all
      next if chunks.empty?

      document.knowledge_chunks.insert_all!(
        chunks.each_with_index.map do |chunk, position|
          {
            position: position,
            start_offset: chunk.fetch(:start_offset),
            end_offset: chunk.fetch(:end_offset),
            content: chunk.fetch(:content),
            created_at: now,
            updated_at: now
          }
        end
      )
    end
  end

  def self.split(content)
    text = content.to_s.strip
    return [] if text.blank?

    chunks = []
    cursor = 0

    while cursor < text.length
      finish = [cursor + CHUNK_CHARS, text.length].min
      if finish < text.length
        boundary = text.rindex(/\s/, finish)
        finish = boundary if boundary && boundary > cursor + (CHUNK_CHARS / 2)
      end

      excerpt = text[cursor...finish].to_s.strip
      unless excerpt.empty?
        leading_trim = text[cursor...finish].to_s.index(/\S/) || 0
        trailing_trim = text[cursor...finish].to_s.rstrip.length
        chunks << {
          start_offset: cursor + leading_trim,
          end_offset: cursor + trailing_trim,
          content: excerpt
        }
      end

      break if finish >= text.length

      next_cursor = finish - OVERLAP_CHARS
      cursor = next_cursor > cursor ? next_cursor : finish
    end

    chunks
  end

  private_class_method :split
end
