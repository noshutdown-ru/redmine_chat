# frozen_string_literal: true

class AddChatNotificationsRoom < ActiveRecord::Migration[6.1]
  def change
    # Lets viewing a room clear its mention notifications.
    add_column :chat_notifications, :chat_room_id, :integer
    add_index :chat_notifications, [:user_id, :chat_room_id]
  end
end
