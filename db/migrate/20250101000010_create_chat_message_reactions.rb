# frozen_string_literal: true

class CreateChatMessageReactions < ActiveRecord::Migration[6.1]
  def change
    create_table :chat_message_reactions do |t|
      t.integer :chat_message_id, null: false
      t.integer :user_id, null: false
      t.string :emoji, null: false, limit: 64
      t.timestamps
    end
    add_index :chat_message_reactions, [:chat_message_id, :user_id, :emoji],
              unique: true, name: 'idx_chat_message_reactions_uniq'
    add_index :chat_message_reactions, :chat_message_id
  end
end
