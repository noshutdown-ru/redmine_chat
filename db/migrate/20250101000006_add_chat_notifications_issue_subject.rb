# frozen_string_literal: true

class AddChatNotificationsIssueSubject < ActiveRecord::Migration[6.1]
  def change
    # Denormalised from issues.subject so /chat/poll never joins issues.
    add_column :chat_notifications, :issue_subject, :string
  end
end
