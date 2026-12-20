# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class ChatControllerTest < Redmine::ControllerTest
  fixtures :users, :projects, :issues, :issue_statuses, :trackers, :projects_trackers,
           :enabled_modules, :members, :member_roles, :roles, :watchers

  def setup
    # fixture_file_upload resolves against Redmine's fixture dir; copy the
    # plugin fixture there for the duration of the test run.
    @emoji_fixture_src = Rails.root.join('plugins/redmine_chat/test/fixtures/files/test.png')
    @emoji_fixture_dst = Rails.root.join('test/fixtures/files/test.png')
    FileUtils.mkdir_p(@emoji_fixture_dst.dirname)
    FileUtils.cp(@emoji_fixture_src, @emoji_fixture_dst)
    @issue = Issue.find(1)
    ChatNotification.delete_all
    ChatMute.delete_all
    ChatUserPref.delete_all
    ChatIssueRead.delete_all
    ChatMessage.delete_all
  end

  def login_as(login)
    @request.session[:user_id] = User.find_by!(login: login).id
  end

  def get_json(action, params = {})
    request.env["HTTP_ACCEPT"] = "application/json"
    get action, params: params
  end

  def post_json(action, params = {})
    request.env["HTTP_ACCEPT"] = "application/json"
    post action, params: params
  end

  def teardown
    FileUtils.rm_f(@emoji_fixture_dst)
    FileUtils.rm_rf(Rails.root.join('files', 'chat_emojis'))
  end

  test 'poll requires login' do
    get :poll
    assert_response 302
  end

  test 'users endpoint exposes only safe fields' do
    login_as "admin"
    get_json :users
    assert_response :success
    body = JSON.parse(@response.body)
    assert body.any?
    body.each do |u|
      assert_equal %w[avatar id login name online], u.keys.sort
    end
  end

  test 'issue message notifies issue recipients and stubs their read tracker' do
    login_as "admin"
    assert_difference('ChatNotification.count') do
      post_json :create_issue_message,  issue_id: @issue.id, content: 'hello all' 
    end
    assert_response :success
    # recipients (author/assignee/watchers, minus sender) get a read row at
    # the current message so the issue appears in their Issues list
    notif = ChatNotification.last
    assert ChatIssueRead.exists?(user_id: notif.user_id, issue_id: @issue.id)
  end

  test 'issue_poll with read=1 clears pending notifications' do
    admin = User.find(1)
    ChatNotification.create!(user_id: admin.id, issue_id: @issue.id, issue_subject: @issue.subject,
                             message: 'pending', read: false)
    ChatMessage.create!(user_id: admin.id, issue_id: @issue.id, content: 'seen already')

    login_as "admin"
    get_json :issue_poll,  issue_id: @issue.id, since_id: 0, read: 1 
    assert_response :success
    assert ChatNotification.where(user_id: admin.id, read: false).none?
    assert_equal 0, JSON.parse(@response.body)['unread']
  end

  test 'muted issue suppresses notifications' do
    author = @issue.author
    ChatMute.create!(user_id: author.id, scope_type: 'issue', scope_id: @issue.id)
    login_as "admin"
    assert_no_difference('ChatNotification.where(user_id: author.id).count') do
      post_json :create_issue_message,  issue_id: @issue.id, content: 'while muted' 
    end
  end

  test 'mentions level suppresses plain messages, allows mentions' do
    author = @issue.author
    ChatUserPref.set_level(author.id, 'mentions')
    login_as "admin"
    assert_no_difference('ChatNotification.where(user_id: author.id).count') do
      post_json :create_issue_message,  issue_id: @issue.id, content: 'plain text' 
    end
    assert_difference('ChatNotification.where(user_id: author.id).count') do
      post_json :create_issue_message, issue_id: @issue.id, content: "ping @#{author.login}"
    end
  end

  test 'mute endpoint toggles' do
    login_as "admin"
    post :mute, params: { scope_type: 'issue', scope_id: @issue.id }
    assert_response :success
    assert ChatMute.muted?(1, 'issue', @issue.id)
    post :mute, params: { scope_type: 'issue', scope_id: @issue.id }
    assert_not ChatMute.muted?(1, 'issue', @issue.id)
    post :mute, params: { scope_type: 'bogus', scope_id: 1 }
    assert_response :success
  end

  test 'prefs endpoint sets and returns level' do
    login_as "admin"
    post :prefs, params: { level: 'mentions' }
    assert_response :success
    assert_equal 'mentions', JSON.parse(@response.body)['level']
    get :prefs
    assert_equal 'mentions', JSON.parse(@response.body)['level']
  end

  test 'thread view and reply notify participants' do
    jsmith = User.find(2)
    root = ChatMessage.create!(user_id: jsmith.id, issue_id: @issue.id, content: 'root')
    login_as "admin"

    get_json :thread,  message_id: root.id, since_id: 0 
    assert_response :success
    data = JSON.parse(@response.body)
    assert_equal root.id, data['root']['id']

    assert_difference('ChatNotification.where(user_id: jsmith.id).count') do
      post_json :create_reply,  message_id: root.id, content: 'replying' 
    end
    assert ChatMessage.exists?(parent_id: root.id, content: 'replying')
  end

  test 'thread reply muted on the thread level does not notify' do
    jsmith = User.find(2)
    root = ChatMessage.create!(user_id: jsmith.id, issue_id: @issue.id, content: 'root2')
    ChatMute.create!(user_id: jsmith.id, scope_type: 'thread', scope_id: root.id)
    login_as "admin"
    assert_no_difference('ChatNotification.where(user_id: jsmith.id).count') do
      post_json :create_reply,  message_id: root.id, content: 'muted reply' 
    end
  end

  test 'toggle reaction adds then removes, returning grouped counts' do
    admin = User.find(1)
    msg = ChatMessage.create!(user_id: admin.id, issue_id: @issue.id, content: 'react target')
    login_as "admin"

    post :toggle_reaction, params: { message_id: msg.id, emoji: '👍' }
    assert_response :success
    body = JSON.parse(@response.body)
    assert_equal 1, body['reactions'].size
    assert_equal '👍', body['reactions'][0]['emoji']
    assert body['reactions'][0]['mine']

    post :toggle_reaction, params: { message_id: msg.id, emoji: '👍' }
    assert_equal 0, JSON.parse(@response.body)['reactions'].size
  end

  test 'reactions on invisible message are forbidden' do
    invisible = ChatMessage.create!(user_id: 2, issue_id: @issue.id, content: 'hidden root check')
    login_as "admin"
    post :toggle_reaction, params: { message_id: 99_999_999, emoji: '👍' }
    assert_response 404
    # a message in a room the user is not a member of
    room = ChatRoom.create!(name: 'secret', is_direct: false)
    other = ChatMessage.create!(user_id: 2, chat_room_id: room.id, content: 'other room')
    ChatRoomUser.create!(chat_room_id: room.id, user_id: 2)
    post :toggle_reaction, params: { message_id: other.id, emoji: '👍' }
    assert_response 403
    assert_not ChatMessageReaction.exists?(chat_message_id: other.id)
    assert ChatMessage.exists?(id: invisible.id)
  end

  test 'poll carries reactions for recent messages' do
    admin = User.find(1)
    msg = ChatMessage.create!(user_id: admin.id, issue_id: @issue.id, content: 'with reaction')
    ChatMessageReaction.create!(chat_message_id: msg.id, user_id: admin.id, emoji: '🎉')
    login_as "admin"
    get_json :issue_poll,  issue_id: @issue.id, since_id: 0, read: 1 
    reactions = JSON.parse(@response.body)['reactions']
    row = reactions.find { |r| r['message_id'] == msg.id && r['emoji'] == '🎉' }
    assert row, 'expected grouped reaction in poll payload'
    assert_equal 1, row['count']
  end

  test 'leave_room removes membership' do
    admin = User.find(1)
    room = ChatRoom.create!(name: 'leavers', is_direct: false)
    ChatRoomUser.create!(chat_room_id: room.id, user_id: admin.id)
    login_as "admin"
    post :leave_room, params: { room_id: room.id }
    assert_response :success
    assert_not ChatRoomUser.exists?(chat_room_id: room.id, user_id: admin.id)
  end

  test 'custom emoji upload requires admin and works for admin' do
    jsmith = User.find(2)
    login_as "jsmith"
    get :emojis
    assert_response 403

    login_as "admin"
    get :emojis
    assert_response :success

    # Exercise the upload logic directly (multipart test requests are
    # unreliable under the current test framework).
    tempfile = Tempfile.new(['sparkle', '.png'])
    tempfile.binmode
    tempfile.write(File.binread(@emoji_fixture_src))
    tempfile.rewind
    upload = ActionDispatch::Http::UploadedFile.new(
      tempfile: tempfile, filename: 'test.png', type: 'image/png'
    )
    controller = ChatController.new
    controller.set_request!(ActionDispatch::TestRequest.create)
    controller.set_response!(ActionDispatch::TestResponse.new)
    controller.params = ActionController::Parameters.new(name: 'sparkle', file: upload)
    User.current = User.find(1)
    controller.create_emoji
    assert File.exist?(Rails.root.join('files', 'chat_emojis', 'sparkle.png'))

    get :emoji_asset, params: { name: 'sparkle' }
    assert_response :success

    get_json :emojis
    list = JSON.parse(@response.body)
    assert list.any? { |e| e['name'] == 'sparkle' }

    delete :destroy_emoji, params: { name: 'sparkle' }
    assert_response 302
    assert_not File.exist?(Rails.root.join('files', 'chat_emojis', 'sparkle.png'))
  end

  test 'emoji picker list is unavailable to anonymous' do
    get_json :emojis
    assert_response 403
  end

  test 'channels admin page requires admin' do
    login_as 'jsmith'
    get :channels
    assert_response 403
    login_as 'admin'
    get :channels
    assert_response :success
  end

  test 'rename channel' do
    room = ChatRoom.create!(name: 'old-name', is_direct: false)
    login_as 'admin'
    post :rename_channel, params: { id: room.id, name: 'new-name' }
    assert_equal 'new-name', room.reload.name
    post :rename_channel, params: { id: room.id, name: '   ' }
    assert_equal 'new-name', room.reload.name
  end

  test 'retention update accepts known option and rejects unknown' do
    room = ChatRoom.create!(name: 'retention-room', is_direct: false)
    login_as 'admin'
    post :channel_retention, params: { id: room.id, retention_days: '180' }
    assert_equal 180, room.reload.retention_days
    post :channel_retention, params: { id: room.id, retention_days: '7' }
    assert_nil room.reload.retention_days
  end

  test 'destroy channel removes full history' do
    room = ChatRoom.create!(name: 'doomed', is_direct: false)
    jsmith = User.find(2)
    ChatRoomUser.create!(chat_room_id: room.id, user_id: jsmith.id)
    msg = ChatMessage.create!(user_id: jsmith.id, chat_room_id: room.id, content: 'history')
    ChatMessageReaction.create!(chat_message_id: msg.id, user_id: jsmith.id, emoji: '🎉')
    ChatNotification.create!(user_id: jsmith.id, chat_room_id: room.id, message: 'mention', read: false)
    login_as 'admin'
    assert_difference('ChatRoom.count', -1) do
      delete :destroy_channel, params: { id: room.id }
    end
    assert_not ChatMessage.exists?(id: msg.id)
    assert_not ChatMessageReaction.exists?(chat_message_id: msg.id)
    assert_not ChatNotification.exists?(chat_room_id: room.id)
    assert_not ChatRoomUser.exists?(chat_room_id: room.id)
  end

  test 'non-admin cannot delete channel' do
    room = ChatRoom.create!(name: 'keepme', is_direct: false)
    login_as 'jsmith'
    delete :destroy_channel, params: { id: room.id }
    assert_response 403
    assert ChatRoom.exists?(room.id)
  end

  test 'direct rooms are not manageable as channels' do
    dm = ChatRoom.create!(is_direct: true)
    login_as 'admin'
    delete :destroy_channel, params: { id: dm.id }
    assert_response 404
    assert ChatRoom.exists?(dm.id)
  end

  test 'group mention notifies group members' do
    g = Group.create!(lastname: 'Devops', status: 1)
    member = User.find(3)
    g.users << member
    login_as 'admin'
    assert_difference('ChatNotification.where(user_id: member.id).count') do
      post_json :create_issue_message, issue_id: @issue.id, content: 'deploy please @g:devops'
    end
  end

  test 'thread window renders standalone page' do
    root = ChatMessage.create!(user_id: 2, issue_id: @issue.id, content: 'root for window')
    login_as 'admin'
    get :thread_window, params: { message_id: root.id }
    assert_response :success
    assert_match 'root for window', @response.body
    get :thread_window, params: { message_id: 99_999_999 }
    assert_response 404
  end

  test 'groups endpoint returns safe fields and excludes builtins' do
    g = Group.create!(lastname: 'Deploy Crew', status: 1)
    login_as 'admin'
    get_json :users, type: 'groups'
    assert_response :success
    body = JSON.parse(@response.body)
    assert_includes body.map { |x| x['id'] }, g.id
    # built-in pseudo-groups (Anonymous users etc.) are not mentionable
    assert_not_includes body.map { |x| x['name'] }, 'Anonymous users'
    body.each do |x|
      assert_equal %w[avatar id login name online], x.keys.sort
    end
  end

  test 'roles endpoint lists project roles for an issue' do
    login_as 'admin'
    get_json :users, type: 'roles', issue_id: @issue.id
    assert_response :success
    body = JSON.parse(@response.body)
    assert body.any?
    body.each { |x| assert_equal %w[avatar id login name online], x.keys.sort }
  end
end
