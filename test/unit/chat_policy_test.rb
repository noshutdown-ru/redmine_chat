# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class ChatPolicyTest < ActiveSupport::TestCase
  fixtures :users

  def setup
    @helper = Object.new.extend(RedmineChat::ChatHelper)
    @user = User.find(2) # jsmith
    ChatMute.delete_all
    ChatUserPref.delete_all
  end

  def teardown
    ChatMute.delete_all
    ChatUserPref.delete_all
  end

  test 'default level notifies everything' do
    assert @helper.chat_notify_allowed?(@user.id, [%w[room 1]])
    assert @helper.chat_notify_allowed?(@user.id, [%w[issue 1]], mentioned: false)
  end

  test 'mentions level notifies only mentions except DMs' do
    ChatUserPref.set_level(@user.id, 'mentions')
    assert_not @helper.chat_notify_allowed?(@user.id, [%w[room 1]], mentioned: false)
    assert @helper.chat_notify_allowed?(@user.id, [%w[room 1]], mentioned: true)
    # DMs always notify unless muted, regardless of level
    assert @helper.chat_notify_allowed?(@user.id, [%w[room 2]], mentioned: false, dm: true)
  end

  test 'none level silences even mentions except DMs' do
    ChatUserPref.set_level(@user.id, 'none')
    assert_not @helper.chat_notify_allowed?(@user.id, [%w[issue 1]], mentioned: true)
    assert @helper.chat_notify_allowed?(@user.id, [%w[room 1]], dm: true)
  end

  test 'mute on any scope silences notification' do
    ChatMute.create!(user_id: @user.id, scope_type: 'thread', scope_id: 7)
    ChatMute.create!(user_id: @user.id, scope_type: 'issue', scope_id: 3)
    assert_not @helper.chat_notify_allowed?(@user.id, [%w[thread 7], %w[issue 3]], mentioned: true)
    assert_not @helper.chat_notify_allowed?(@user.id, [%w[thread 7]])
    assert_not @helper.chat_notify_allowed?(@user.id, [%w[issue 3]])
    assert @helper.chat_notify_allowed?(@user.id, [%w[thread 8], %w[issue 4]])
  end

  test 'thread reply policy respects thread then issue mute' do
    ChatMute.create!(user_id: @user.id, scope_type: 'issue', scope_id: 3)
    assert_not @helper.chat_notify_allowed?(@user.id, [%w[thread 9], %w[issue 3]], mentioned: true)
  end
end
