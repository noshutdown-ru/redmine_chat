# frozen_string_literal: true

class ChatIssueRead < ActiveRecord::Base
  belongs_to :user
  belongs_to :issue

  validates :user_id, uniqueness: { scope: :issue_id }
end
