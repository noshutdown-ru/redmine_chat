# frozen_string_literal: true

class AddChatRoomsRetention < ActiveRecord::Migration[6.1]
  def change
    # NULL / 0 = keep history forever.
    add_column :chat_rooms, :retention_days, :integer
  end
end
