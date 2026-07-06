# frozen_string_literal: true

class CreateChatRoomUsers < ActiveRecord::Migration[6.1]
  def change
    create_table :chat_room_users do |t|
      t.integer :chat_room_id, null: false
      t.integer :user_id, null: false
      t.integer :last_read_message_id, null: false, default: 0
      t.timestamps
    end
    add_index :chat_room_users, [:chat_room_id, :user_id], unique: true, name: 'idx_chat_room_users_room_user'
    add_index :chat_room_users, :user_id
  end
end
