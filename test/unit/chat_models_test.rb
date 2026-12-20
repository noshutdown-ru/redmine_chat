# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class ChatModelsTest < ActiveSupport::TestCase
  fixtures :users

  test 'message requires a room or an issue' do
    m = ChatMessage.new(user_id: 2, content: 'hi')
    assert_not m.valid?
    m.issue_id = 1
    assert m.valid?
  end

  test 'message content is required' do
    m = ChatMessage.new(user_id: 2, issue_id: 1, content: '   ')
    assert_not m.valid?
  end

  test 'user pref level defaults to all' do
    assert_equal 'all', ChatUserPref.level_for(999_999)
  end

  test 'user pref set_level validates' do
    ChatUserPref.set_level(2, 'mentions')
    assert_equal 'mentions', ChatUserPref.level_for(2)
    ChatUserPref.set_level(2, 'bogus')
    assert_equal 'mentions', ChatUserPref.level_for(2)
  end

  test 'reaction is unique per user and emoji' do
    m = ChatMessage.create!(user_id: 2, issue_id: 1, content: 'react to me')
    ChatMessageReaction.create!(chat_message_id: m.id, user_id: 2, emoji: '👍')
    assert_raises ActiveRecord::RecordInvalid do
      ChatMessageReaction.create!(chat_message_id: m.id, user_id: 2, emoji: '👍')
    end
    assert ChatMessageReaction.create!(chat_message_id: m.id, user_id: 2, emoji: '🔥')
  end

  test 'presence heartbeat is idempotent per user' do
    ChatPresence.heartbeat(User.find(2))
    ChatPresence.heartbeat(User.find(2))
    assert_equal 1, ChatPresence.where(user_id: 2).count
    assert ChatPresence.online_user_ids.include?(2)
  end
end
