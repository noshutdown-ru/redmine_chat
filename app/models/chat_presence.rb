# frozen_string_literal: true

class ChatPresence < ActiveRecord::Base
  belongs_to :user

  ONLINE_WINDOW = 30.seconds

  def self.heartbeat(user)
    now = Time.now
    upsert({ user_id: user.id, last_seen_at: now, updated_at: now }, unique_by: :user_id)
  rescue StandardError => e
    Rails.logger.error("[redmine_chat] presence heartbeat failed: #{e.message}")
  end

  def self.online_user_ids
    where('last_seen_at > ?', ONLINE_WINDOW.ago).pluck(:user_id)
  end
end
