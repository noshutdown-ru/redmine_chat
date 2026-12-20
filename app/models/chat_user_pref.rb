# frozen_string_literal: true

# Per-user default notification level for conversations.
class ChatUserPref < ActiveRecord::Base
  belongs_to :user

  validates :user_id, uniqueness: true
  validates :level, inclusion: { in: %w[all mentions none] }

  def self.level_for(user_id)
    where(user_id: user_id).pick(:level) || 'all'
  end

  def self.set_level(user_id, level)
    return unless %w[all mentions none].include?(level)

    find_or_initialize_by(user_id: user_id).update(level: level)
  end
end
