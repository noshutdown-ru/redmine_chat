# frozen_string_literal: true

# Emoji is a raw unicode char or a ":name:" shortcode for custom emoji.
class ChatMessageReaction < ActiveRecord::Base
  belongs_to :chat_message
  belongs_to :user

  validates :chat_message_id, uniqueness: { scope: [:user_id, :emoji] }
end
