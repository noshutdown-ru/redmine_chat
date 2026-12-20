# frozen_string_literal: true

class ChatMessage < ActiveRecord::Base
  belongs_to :chat_room, optional: true
  belongs_to :issue, optional: true
  belongs_to :author, class_name: 'User', foreign_key: 'user_id'

  validates :content, presence: true
  validates :user_id, presence: true
  validate :room_or_issue_present

  private

  def room_or_issue_present
    errors.add(:base, 'must belong to a room or an issue') if chat_room_id.blank? && issue_id.blank?
  end
end
