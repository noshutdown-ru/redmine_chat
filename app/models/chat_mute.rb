# frozen_string_literal: true

# scope_type: 'room' | 'issue' | 'thread'; scope_id: the record id.
class ChatMute < ActiveRecord::Base
  belongs_to :user

  validates :user_id, uniqueness: { scope: [:scope_type, :scope_id] }
  validates :scope_type, inclusion: { in: %w[room issue thread] }

  def self.muted?(user_id, scope_type, scope_id)
    where(user_id: user_id, scope_type: scope_type, scope_id: scope_id).exists?
  end

  def self.muted_scopes(user_id)
    where(user_id: user_id).pluck(:scope_type, :scope_id)
  end
end
