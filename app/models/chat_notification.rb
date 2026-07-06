# frozen_string_literal: true

class ChatNotification < ActiveRecord::Base
  belongs_to :user
  belongs_to :issue, optional: true
end
