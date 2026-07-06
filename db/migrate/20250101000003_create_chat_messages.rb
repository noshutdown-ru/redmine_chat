# frozen_string_literal: true

class CreateChatMessages < ActiveRecord::Migration[6.1]
  def change
    create_table :chat_messages do |t|
      t.integer :chat_room_id, null: false
      t.integer :user_id, null: false
      t.text    :content, null: false
      t.timestamps
    end
    add_index :chat_messages, [:chat_room_id, :id]
  end
end
