# frozen_string_literal: true

class CreateChatRooms < ActiveRecord::Migration[6.1]
  def change
    create_table :chat_rooms do |t|
      t.string  :name
      t.boolean :is_direct, null: false, default: false
      t.timestamps
    end
  end
end
