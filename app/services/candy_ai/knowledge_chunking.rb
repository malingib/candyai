# frozen_string_literal: true

# Creates deterministic, overlapping excerpts for retrieval without replacing
# the canonical source text stored on KnowledgeDocument.
class CandyAI::KnowledgeChunking
  CHUNK_CHARS = 1_200
  OVERLAP_CHARS = 150

  def self.refresh!(document)
    chunks = split(document.content.to_s)
    document.class.transaction do
      document.knowledge_chunks.delete_all
      chunks.each_with_index do |chunk, position|
        document.knowledge_chunks.create!(
          position: position,
          start_offset: chunk.fetch(:start_offset),
          end_offset: chunk.fetch(:end_offset),
          content: chunk.fetch(:content)
        )
      end
    end
  end

  def self.split(content)
    text = content.to_s
    return [] if text.blank?

    chunks = []
    cursor = 0
    while cursor < text.length
      finish = chunk_end(text, cursor)
      append_chunk(chunks, text, cursor, finish)
      break if finish >= text.length

      cursor = [finish - OVERLAP_CHARS, cursor + 1].max
    end
    chunks
  end

  def self.chunk_end(text, cursor)
    finish = [cursor + CHUNK_CHARS, text.length].min
    return finish if finish == text.length

    boundary = text.rindex(/\\s/, finish)
    boundary && boundary > cursor + (CHUNK_CHARS / 2) ? boundary : finish
  end
  private_class_method :chunk_end

  def self.append_chunk(chunks, text, cursor, finish)
    excerpt = text[cursor...finish].to_s
    leading_trim = excerpt.index(/\\S/) || excerpt.length
    trailing_trim = excerpt.rstrip.length
    return if leading_trim >= trailing_trim

    chunks << {
      start_offset: cursor + leading_trim,
      end_offset: cursor + trailing_trim,
      content: excerpt[leading_trim...trailing_trim]
    }
  end
  private_class_method :append_chunk
end
