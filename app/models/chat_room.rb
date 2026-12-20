# frozen_string_literal: true

class ChatRoom < ActiveRecord::Base
  has_many :chat_room_users, dependent: :delete_all
  has_many :users, through: :chat_room_users
  has_many :chat_messages, dependent: :delete_all

  validates :name, presence: true, unless: :is_direct?

  RETENTION_OPTIONS = [nil, 30, 180, 365, 1825, 3650].freeze

  # Human friendly title. Direct rooms are named after the other member(s).
  def display_name(current_user = User.current)
    return name if name.present? && !is_direct?

    others = users.to_a.reject { |u| current_user && u.id == current_user.id }
    label = others.map(&:name).join(', ')
    label.presence || name.presence || "##{id}"
  end
end
