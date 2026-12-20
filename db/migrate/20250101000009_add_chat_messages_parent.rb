# frozen_string_literal: true

class AddChatMessagesParent < ActiveRecord::Migration[6.1]
  def change
    add_column :chat_messages, :parent_id, :integer
    add_index :chat_messages, [:parent_id, :id], name: 'idx_chat_messages_parent_id'
  end
end
