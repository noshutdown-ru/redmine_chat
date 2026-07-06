# frozen_string_literal: true

class ChatMessage < ActiveRecord::Base
  belongs_to :chat_room
  belongs_to :author, class_name: 'User', foreign_key: 'user_id'

  validates :content, presence: true
  validates :chat_room_id, presence: true
  validates :user_id, presence: true
end
