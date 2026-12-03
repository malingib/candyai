# frozen_string_literal: true

class CreateCandyAIKnowledgeChunks < ActiveRecord::Migration[7.0]
  def change
    create_table :candy_ai_knowledge_chunks do |t|
      t.references :knowledge_document,
                   null: false,
                   foreign_key: { to_table: :candy_ai_knowledge_documents, on_delete: :cascade }
      t.integer :position, null: false
      t.integer :start_offset, null: false
      t.integer :end_offset, null: false
      t.text :content, null: false
      t.timestamps
    end

    add_index :candy_ai_knowledge_chunks,
              [:knowledge_document_id, :position],
              unique: true,
              name: 'idx_candy_ai_knowledge_chunks_document_position'
  end
end
