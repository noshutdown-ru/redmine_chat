# frozen_string_literal: true

class CreateChatPresences < ActiveRecord::Migration[6.1]
  def change
    create_table :chat_presences do |t|
      t.integer :user_id, null: false
      t.datetime :last_seen_at, null: false
      t.timestamps
    end
    add_index :chat_presences, :user_id, unique: true
    add_index :chat_presences, :last_seen_at
  end
end
