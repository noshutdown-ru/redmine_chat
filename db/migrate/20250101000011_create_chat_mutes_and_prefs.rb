# frozen_string_literal: true

class CreateChatMutesAndPrefs < ActiveRecord::Migration[6.1]
  def change
    # Per-user mutes for notification scopes: 'room' (channel or DM),
    # 'issue' (issue chat), 'thread' (a single thread).
    create_table :chat_mutes do |t|
      t.integer :user_id, null: false
      t.string :scope_type, null: false
      t.integer :scope_id, null: false
      t.timestamps
    end
    add_index :chat_mutes, [:user_id, :scope_type, :scope_id], unique: true, name: 'idx_chat_mutes_uniq'

    # Per-user default notification level: 'all', 'mentions', 'none'.
    create_table :chat_user_prefs do |t|
      t.integer :user_id, null: false
      t.string :level, null: false, default: 'all'
      t.timestamps
    end
    add_index :chat_user_prefs, :user_id, unique: true
  end
end
