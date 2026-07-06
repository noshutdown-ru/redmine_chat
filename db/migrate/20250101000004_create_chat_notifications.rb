# frozen_string_literal: true

class CreateChatNotifications < ActiveRecord::Migration[6.1]
  def change
    create_table :chat_notifications do |t|
      t.integer :user_id, null: false
      t.integer :issue_id
      t.string  :message
      t.boolean :read, null: false, default: false
      t.timestamps
    end
    add_index :chat_notifications, [:user_id, :read]
  end
end
