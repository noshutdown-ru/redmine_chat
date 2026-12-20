# frozen_string_literal: true

class AddIssueChat < ActiveRecord::Migration[6.1]
  def change
    # Issue chat messages live in chat_messages with a null chat_room_id.
    change_column_null :chat_messages, :chat_room_id, true
    add_column :chat_messages, :issue_id, :integer
    add_index :chat_messages, [:issue_id, :id], name: 'idx_chat_messages_issue_id'

    create_table :chat_issue_reads do |t|
      t.integer :user_id, null: false
      t.integer :issue_id, null: false
      t.integer :last_read_message_id, null: false, default: 0
      t.timestamps
    end
    add_index :chat_issue_reads, [:user_id, :issue_id], unique: true, name: 'idx_chat_issue_reads_user_issue'
    add_index :chat_issue_reads, :issue_id
  end
end
