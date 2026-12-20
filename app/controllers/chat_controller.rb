# frozen_string_literal: true

class ChatController < ApplicationController
  helper RedmineChat::ChatHelper
  include RedmineChat::ChatHelper

  before_action :require_login
  before_action :find_issue_for_chat, only: [:issue_poll, :create_issue_message]
  before_action :find_thread_root, only: [:thread, :create_reply, :thread_window]
  before_action :find_reaction_message, only: [:toggle_reaction]
  accept_api_auth :poll, :issue_poll, :create_issue_message, :users, :thread, :create_reply, :toggle_reaction

  # Main chat page (hub). The layout is the same two-column UI as the
  # floating widget; messages load through /chat/poll.
  def index
    @open_room_id = params[:room_id].to_i
  end

  # Create a direct or group conversation.
  def create_room
    room = nil
    if params[:target_user_id].present?
      other = User.active.find_by(id: params[:target_user_id])
      room = find_or_create_direct_room(User.current, other) if other
    else
      room = ChatRoom.new(name: params[:name].presence || l(:label_chat_new_room), is_direct: false)
      if room.save
        ids = (Array(params[:user_ids]).map(&:to_i) + [User.current.id]).uniq
        ids.each { |uid| ChatRoomUser.create(chat_room_id: room.id, user_id: uid) }
      end
    end

    if room&.persisted?
      respond_to do |format|
        format.json { render json: { id: room.id, name: room.display_name(User.current), is_direct: room.is_direct? } }
        format.html { redirect_to chat_room_path(room_id: room.id) }
      end
    else
      redirect_to chat_path
    end
  end

  # Post a message to a room.
  def create_message
    room = accessible_room(params[:room_id])
    return render_403 unless room

    message = nil
    content = params[:content].to_s.strip
    if content.present?
      message = ChatMessage.create(chat_room_id: room.id, user_id: User.current.id, content: content)
      notify_room_mentions(message, room)
      mark_room_read(room, message.id)
    end

    respond_to do |format|
      format.json { render json: (message ? message_json(message) : {}) }
      format.html { redirect_to chat_room_path(room_id: room.id) }
    end
  end

  # Mention notifications inside a room chat. Group mentions only reach
  # existing room members (a room stays invisible to non-members).
  def notify_room_mentions(message, room)
    members = room.users.to_a
    mentioned = (mentioned_users(message.content, members) +
                 mentioned_group_users(message.content)).select { |u| members.include?(u) }.uniq
    mentioned
      .reject { |u| u.id == message.user_id }
      .each do |user|
        next unless chat_notify_allowed?(user.id, [%w[room room.id]], mentioned: true, dm: room.is_direct?)

        ChatNotification.create(
          user_id: user.id,
          issue_id: nil,
          issue_subject: nil,
          chat_room_id: room.id,
          message: "#{room.display_name(User.current)} — #{User.current.name}: #{message.content.truncate(60)}",
          read: false
        )
      end
  rescue => e
    Rails.logger.error("[redmine_chat] room mention notify failed: #{e.message}")
  end

  # Mark all messages in a room as read for the current user.
  def mark_read
    room = accessible_room(params[:room_id])
    return render_403 unless room

    mark_room_read(room, room.chat_messages.maximum(:id).to_i)
    render json: { ok: true }
  end

  # Mark a single issue notification as read.
  def read_notification
    notif = ChatNotification.find_by(id: params[:id], user_id: User.current.id)
    notif&.update(read: true)
    render json: { ok: true }
  end

  # Live chat attached to an issue.
  def issue_poll
    scope = ChatMessage.where(issue_id: @issue.id)
    msgs = scope.includes(:author).where('id > ?', params[:since_id].to_i).order(:id).limit(200).to_a

    last_read = ChatIssueRead.find_by(user_id: User.current.id, issue_id: @issue.id)&.last_read_message_id.to_i
    unread = scope.where('id > ? AND user_id <> ?', last_read, User.current.id).count

    if params[:read] == '1'
      mark_issue_read(@issue, msgs.last.id) if msgs.any?
      # Viewing the conversation clears its pending notifications, even when
      # there are no new messages since the last fetch.
      ChatNotification.where(user_id: User.current.id, issue_id: @issue.id, read: false).update_all(read: true)
      unread = 0
    end

    reply_counts = ChatMessage.where(parent_id: msgs.map(&:id)).group(:parent_id).count
    recent_ids = ChatMessage.where(issue_id: @issue.id).order(id: :desc).limit(100).ids.reverse
    render json: {
      messages: msgs.map { |m| message_json(m, reply_counts[m.id]) },
      unread: unread,
      reactions: reactions_for(recent_ids)
    }
  end

  def create_issue_message
    content = params[:content].to_s.strip
    return render json: {} if content.blank?

    message = ChatMessage.create(issue_id: @issue.id, user_id: User.current.id, content: content)
    notify_issue_chat_participants(message)
    respond_to do |format|
      format.json { render json: message_json(message) }
      format.html { redirect_to issue_path(@issue) }
    end
  end

  # Lightweight JSON endpoint polled by the browser. Each call is also the
  # presence heartbeat.
  def poll
    user = User.current
    ChatPresence.heartbeat(user)

    # One indexed join+group query instead of a count per room.
    per_room = ChatMessage.joins("JOIN chat_room_users cru ON cru.chat_room_id = #{ChatMessage.table_name}.chat_room_id AND cru.user_id = #{user.id.to_i}")
                          .where.not(user_id: user.id)
                          .where("#{ChatMessage.table_name}.id > cru.last_read_message_id")
                          .group('chat_room_id').count
    unread = per_room.values.sum

    notifications = ChatNotification.where(user_id: user.id, read: false).order(id: :desc).limit(20).to_a
    rooms = ChatRoom.where(id: ChatRoomUser.where(user_id: user.id).select(:chat_room_id))
                    .order(Arel.sql('is_direct ASC, name ASC')).to_a

    data = {
      unread_messages: unread,
      unread_per_room: per_room,
      unread_notifications: notifications.size,
      notifications: notifications.map { |n| notification_json(n) },
      rooms: rooms.map { |r| room_json(r, user) },
      issues: chat_issue_items(user),
      online: ChatPresence.online_user_ids.first(500),
      pref: ChatUserPref.level_for(user.id),
      mutes: ChatMute.muted_scopes(user.id).map { |t, i| { t: t, id: i } }
    }

    if params[:room_id].present? && (room = accessible_room(params[:room_id]))
      since = params[:since_id].to_i
      msgs = room.chat_messages.includes(:author).where('id > ?', since).order(:id).limit(200).to_a
      reply_counts = ChatMessage.where(parent_id: msgs.map(&:id)).group(:parent_id).count
      data[:messages] = msgs.map { |m| message_json(m, reply_counts[m.id]) }
      mark_room_read(room, msgs.last.id) if msgs.any?
      # Viewing the conversation clears its mention notifications.
      ChatNotification.where(user_id: user.id, chat_room_id: room.id, read: false).update_all(read: true)
      recent_ids = room.chat_messages.order(id: :desc).limit(100).ids.reverse
      data[:reactions] = reactions_for(recent_ids, user)
    end

    render json: data
  end

  # Thread view: root message + its replies. Permission comes from the root's
  # room or issue.
  def thread
    since = params[:since_id].to_i
    msgs = ChatMessage.where(parent_id: @root_message.id)
                      .includes(:author).where('id > ?', since).order(:id).limit(200).to_a

    if @root_message.chat_room_id
      room = @root_message.chat_room
      mark_room_read(room, [msgs.last&.id, @root_message.id].compact.max)
      ChatNotification.where(user_id: User.current.id, chat_room_id: room.id, read: false).update_all(read: true)
    else
      issue = @root_message.issue
      mark_issue_read(issue, [msgs.last&.id, @root_message.id].compact.max)
      ChatNotification.where(user_id: User.current.id, issue_id: issue.id, read: false).update_all(read: true)
    end

    render json: {
      root: message_json(@root_message),
      messages: msgs.map { |m| message_json(m) },
      reactions: reactions_for(msgs.map(&:id) + [@root_message.id])
    }
  end

  # Standalone thread window (pop-out, minimal chrome).
  def thread_window
    @root = @root_message
    @replies = ChatMessage.where(parent_id: @root.id).includes(:author).order(:id).limit(200).to_a
    render layout: false
  end

  # Reply in a thread.
  def create_reply
    content = params[:content].to_s.strip
    return render json: {} if content.blank?

    attrs = { user_id: User.current.id, content: content, parent_id: @root_message.id }
    if @root_message.chat_room_id
      attrs[:chat_room_id] = @root_message.chat_room_id
    else
      attrs[:issue_id] = @root_message.issue_id
    end
    message = ChatMessage.create(attrs)
    notify_thread_participants(message, @root_message)
    render json: message_json(message)
  end

  # Custom emoji management (html = admin manage page, json = names list).
  def emojis
    respond_to do |format|
      format.json { render json: emoji_list }
      format.html do
        render_403 unless User.current.admin?
        @emojis = emoji_list
      end
    end
  end

  def create_emoji
    return render_403 unless User.current.admin?

    name = params[:name].to_s.strip.downcase.gsub(/[^a-z0-9_+-]/, '')
    file = params[:file]
    if name.blank? || file.blank?
      redirect_to chat_emojis_path, notice: l(:notice_chat_emoji_invalid)
      return
    end

    ext = File.extname(file.original_filename.to_s).downcase.delete('.')
    unless %w[png jpg jpeg gif webp].include?(ext) && file.size.to_i < 100.kilobytes
      redirect_to chat_emojis_path, notice: l(:notice_chat_emoji_invalid)
      return
    end

    FileUtils.mkdir_p(emoji_dir)
    emoji_list.each do |e| # remove any previous file for this name
      old = emoji_dir.join("#{e[:name]}.#{e[:ext]}")
      FileUtils.rm_f(old) if e[:name] == name
    end
    file.rewind
    File.binwrite(emoji_dir.join("#{name}.#{ext}"), file.read)
    redirect_to chat_emojis_path, notice: l(:notice_chat_emoji_created)
  end

  def destroy_emoji
    return render_403 unless User.current.admin?

    name = params[:name].to_s
    emoji_list.each do |e|
      FileUtils.rm_f(emoji_dir.join("#{e[:name]}.#{e[:ext]}")) if e[:name] == name
    end
    redirect_to chat_emojis_path, notice: l(:notice_chat_emoji_deleted)
  end

  def emoji_asset
    entry = emoji_list.find { |e| e[:name] == params[:name].to_s }
    return render_404 unless entry

    send_file emoji_dir.join("#{entry[:name]}.#{entry[:ext]}"),
              disposition: 'inline', type: "image/#{entry[:ext] == 'jpg' ? 'jpeg' : entry[:ext]}"
  end

  # Toggle one emoji reaction of the current user on a message.
  def toggle_reaction
    emoji = params[:emoji].to_s.strip[0, 64]
    return render json: { error: 'missing emoji' } if emoji.blank?

    existing = ChatMessageReaction.find_by(chat_message_id: @reaction_message.id, user_id: User.current.id, emoji: emoji)
    if existing
      existing.destroy
    else
      ChatMessageReaction.create(chat_message_id: @reaction_message.id, user_id: User.current.id, emoji: emoji)
    end
    render json: { message_id: @reaction_message.id, reactions: reactions_for([@reaction_message.id]) }
  end

  # Toggle the current user's mute for a notification scope.
  def mute
    scope_type = params[:scope_type].to_s
    scope_id = params[:scope_id].to_i
    return render json: { error: 'bad scope' } unless %w[room issue thread].include?(scope_type) && scope_id.positive?

    existing = ChatMute.find_by(user_id: User.current.id, scope_type: scope_type, scope_id: scope_id)
    if existing
      existing.destroy
      muted = false
    else
      ChatMute.create(user_id: User.current.id, scope_type: scope_type, scope_id: scope_id)
      muted = true
    end
    render json: { muted: muted, scope_type: scope_type, scope_id: scope_id }
  end

  # Per-user default notification level.
  def prefs
    ChatUserPref.set_level(User.current.id, params[:level].to_s) if request.post?
    render json: { level: ChatUserPref.level_for(User.current.id) }
  end

  # Unsubscribe from a channel (group room). DMs cannot be left this way;
  # mute them instead.
  def leave_room
    room = accessible_room(params[:room_id])
    return render_403 unless room

    ChatRoomUser.where(user_id: User.current.id, chat_room_id: room.id).destroy_all
    render json: { ok: true }
  end

  # Admin: channel management (rename, retention, delete with history).
  def channels
    return render_403 unless User.current.admin?

    @channels = ChatRoom.where(is_direct: false).order(:name)
  end

  def rename_channel
    return render_403 unless User.current.admin?

    room = ChatRoom.where(is_direct: false).find_by(id: params[:id])
    return render_404 unless room

    name = params[:name].to_s.strip
    if name.blank? || !room.update(name: name)
      redirect_to chat_channels_admin_path, notice: l(:notice_chat_channel_invalid)
    else
      redirect_to chat_channels_admin_path, notice: l(:notice_chat_channel_renamed)
    end
  end

  def channel_retention
    return render_403 unless User.current.admin?

    room = ChatRoom.where(is_direct: false).find_by(id: params[:id])
    return render_404 unless room

    days = params[:retention_days].to_i
    days = nil unless ChatRoom::RETENTION_OPTIONS.include?(days) && days.positive?
    room.update(retention_days: days)
    redirect_to chat_channels_admin_path, notice: l(:notice_chat_channel_updated)
  end

  # Deleting a channel removes its full history: messages, reactions,
  # notifications and memberships.
  def destroy_channel
    return render_403 unless User.current.admin?

    room = ChatRoom.where(is_direct: false).find_by(id: params[:id])
    return render_404 unless room

    msg_ids = ChatMessage.where(chat_room_id: room.id).ids
    ChatMessageReaction.where(chat_message_id: msg_ids).delete_all
    ChatNotification.where(chat_room_id: room.id).delete_all
    room.destroy
    redirect_to chat_channels_admin_path, notice: l(:notice_chat_channel_deleted)
  end

  # Search for the @mention autocomplete: type=groups returns Redmine groups,
  # type=roles returns the roles present in an issue's project (issue_id
  # required), default returns users.
  def users
    q = params[:q].to_s.strip.downcase
    like = "%#{q}%"

    case params[:type].to_s
    when 'groups'
      # type: 'Group' excludes built-in pseudo-groups (Anonymous/Non members).
      scope = Group.where(status: 1, type: 'Group')
      scope = scope.where('LOWER(lastname) LIKE :q', q: like) if q.present?
      groups = scope.sorted.limit(30).map { |g| { id: g.id, name: g.lastname, login: g.lastname, avatar: nil, online: false } }
      return render json: groups
    when 'roles'
      issue = Issue.visible.find_by(id: params[:issue_id])
      return render json: [] unless issue

      roles = Role.joins(member_roles: :member).where(members: { project_id: issue.project_id }).distinct
      roles = roles.where('LOWER(name) LIKE :q', q: like) if q.present?
      role_items = roles.sorted.limit(30).map { |r| { id: r.id, name: r.name, login: r.name.tr(' ', '_'), avatar: nil, online: false } }
      return render json: role_items
    end

    scope = User.active.sorted
    if q.present?
      scope = scope.where(
        'LOWER(login) LIKE :q OR LOWER(firstname) LIKE :q OR LOWER(lastname) LIKE :q OR LOWER(firstname || \' \' || lastname) LIKE :q',
        q: like
      )
    end
    online = ChatPresence.online_user_ids
    users = scope.limit(30).map { |u| { id: u.id, name: u.name, login: u.login, avatar: chat_gravatar_url(u, 24), online: online.include?(u.id) } }
    render json: users
  end

  private

  def load_rooms
    room_ids = ChatRoomUser.where(user_id: User.current.id).pluck(:chat_room_id)
    @rooms = ChatRoom.where(id: room_ids).order(Arel.sql('is_direct ASC, name ASC')).to_a
  end

  def find_issue_for_chat
    @issue = Issue.visible.find_by(id: params[:issue_id])
    render_404 unless @issue
  end

  def find_thread_root
    @root_message = ChatMessage.find_by(id: params[:message_id])
    return render_404 unless @root_message
    return render_404 unless message_visible?(@root_message)
  end

  def find_reaction_message
    @reaction_message = ChatMessage.find_by(id: params[:message_id])
    return render_404 unless @reaction_message
    return render_403 unless message_visible?(@reaction_message)
  end

  def message_visible?(message)
    if message.chat_room_id
      accessible_room(message.chat_room_id).present?
    elsif message.issue_id
      Issue.visible.where(id: message.issue_id).exists?
    else
      false
    end
  end

  # Grouped reactions for a set of messages:
  # [{message_id, emoji, count, mine, users: [name...]}]
  def reactions_for(message_ids, user = User.current)
    rows = ChatMessageReaction.where(chat_message_id: message_ids).includes(:user).to_a
    grouped = rows.group_by { |r| [r.chat_message_id, r.emoji] }
    grouped.map do |(message_id, emoji), rs|
      {
        message_id: message_id,
        emoji: emoji,
        count: rs.size,
        mine: rs.any? { |r| r.user_id == user.id },
        users: rs.map { |r| r.user.name }
      }
    end
  end

  # Replying notifies thread participants plus anyone mentioned in the reply,
  # subject to the notification policy (thread/room/issue mutes + user level).
  def notify_thread_participants(message, root)
    participant_ids = ChatMessage.where(parent_id: root.id).or(ChatMessage.where(id: root.id)).pluck(:user_id).uniq
    participants = User.where(id: participant_ids).to_a

    if root.issue_id
      issue = root.issue
      mentioned = (mentioned_users(message.content) +
                   mentioned_group_users(message.content) +
                   mentioned_role_users(message.content, issue.project)).uniq
      recipients = (mentioned + participants)
      recipients.uniq.reject { |u| !u.is_a?(User) || !u.active? || u.id == message.user_id }.each do |user|
        next unless chat_notify_allowed?(
          user.id, [['thread', root.id], ['issue', issue.id]], mentioned: mentioned.include?(user)
        )

        ChatNotification.create(
          user_id: user.id,
          issue_id: issue.id,
          issue_subject: issue.subject,
          message: "#{User.current.name} (thread): #{message.content.truncate(60)}",
          read: false
        )
        ChatIssueRead.find_or_create_by(user_id: user.id, issue_id: issue.id) do |row|
          row.last_read_message_id = message.id
        end
      end
    else
      room = root.chat_room
      members = room.users.to_a
      mentioned = (mentioned_users(message.content, members) +
                   mentioned_group_users(message.content)).select { |u| members.include?(u) }.uniq
      recipients = (mentioned + participants.select { |u| members.include?(u) })
      recipients.uniq.reject { |u| !u.is_a?(User) || !u.active? || u.id == message.user_id }.each do |user|
        next unless chat_notify_allowed?(
          user.id, [['thread', root.id], ['room', room.id]], mentioned: mentioned.include?(user), dm: room.is_direct?
        )

        ChatNotification.create(
          user_id: user.id,
          chat_room_id: room.id,
          message: "#{room.display_name(User.current)} (thread) — #{User.current.name}: #{message.content.truncate(60)}",
          read: false
        )
      end
    end
  rescue => e
    Rails.logger.error("[redmine_chat] thread notify failed: #{e.message}")
  end

  def mark_issue_read(issue, last_id)
    return if last_id.to_i <= 0

    cir = ChatIssueRead.find_or_create_by(user_id: User.current.id, issue_id: issue.id)
    cir.update(last_read_message_id: last_id) if last_id.to_i > cir.last_read_message_id.to_i
  end

  # Badge + beep + desktop notification for users away from the issue page,
  # through the same pipeline the global poll already serves. Mentioned users
  # are resolved across all active users, even non-members. Every recipient
  # also gets a read-tracker row so the issue chat appears in their Issues
  # list with the unread count.
  def notify_issue_chat_participants(message)
    issue = message.issue
    mentioned = (mentioned_users(message.content) +
                 mentioned_group_users(message.content) +
                 mentioned_role_users(message.content, issue.project)).uniq
    recipients = mentioned + [issue.author, issue.assigned_to] + issue.watcher_users.to_a
    recipients.uniq.reject { |u| !u.is_a?(User) || !u.active? || u.id == message.user_id }.each do |user|
      next unless chat_notify_allowed?(user.id, [['issue', issue.id]], mentioned: mentioned.include?(user))

      ChatNotification.create(
        user_id: user.id,
        issue_id: issue.id,
        issue_subject: issue.subject,
        message: "#{User.current.name}: #{message.content.truncate(60)}",
        read: false
      )
      # Only on first creation: history before this message counts as read,
      # the mention/notification itself is the alert.
      ChatIssueRead.find_or_create_by(user_id: user.id, issue_id: issue.id) do |row|
        row.last_read_message_id = message.id
      end
    end
  rescue => e
    Rails.logger.error("[redmine_chat] issue chat notify failed: #{e.message}")
  end

  def accessible_room(room_id)
    return nil if room_id.blank?

    ChatRoom.joins(:chat_room_users)
            .where(id: room_id, chat_room_users: { user_id: User.current.id })
            .first
  end

  def mark_room_read(room, last_id)
    return if last_id.to_i <= 0

    cru = ChatRoomUser.find_or_create_by(chat_room_id: room.id, user_id: User.current.id)
    cru.update(last_read_message_id: last_id) if last_id.to_i > cru.last_read_message_id.to_i
  end

  def find_or_create_direct_room(user_a, user_b)
    existing = ChatRoom.where(is_direct: true)
                       .joins(:chat_room_users)
                       .where(chat_room_users: { user_id: [user_a.id, user_b.id] })
                       .group('chat_rooms.id')
                       .having('COUNT(DISTINCT chat_room_users.user_id) = 2')
                       .first
    return existing if existing

    room = ChatRoom.create(name: nil, is_direct: true)
    ChatRoomUser.create(chat_room_id: room.id, user_id: user_a.id)
    ChatRoomUser.create(chat_room_id: room.id, user_id: user_b.id)
    room
  end

  def emoji_dir
    dir = Rails.root.join('files', 'chat_emojis')
    FileUtils.mkdir_p(dir) unless Dir.exist?(dir)
    dir
  end

  def emoji_list
    Dir.children(emoji_dir).sort.map do |fname|
      next nil unless fname =~ /\A([a-z0-9_+-]+)\.(png|jpg|jpeg|gif|webp)\z/

      { name: Regexp.last_match(1), ext: Regexp.last_match(2), url: chat_emoji_asset_path(Regexp.last_match(1)) }
    end.compact
  end

  def chat_issue_items(user)
    issue_ids = ChatIssueRead.where(user_id: user.id).pluck(:issue_id)
    return [] if issue_ids.empty?

    visible = Issue.where(id: issue_ids).visible
    latest = ChatMessage.where(issue_id: issue_ids).group(:issue_id).maximum(:id)
    unread_per_issue = ChatMessage.joins("JOIN chat_issue_reads cir ON cir.issue_id = #{ChatMessage.table_name}.issue_id AND cir.user_id = #{user.id.to_i}")
                                  .where.not(user_id: user.id)
                                  .where("#{ChatMessage.table_name}.id > cir.last_read_message_id")
                                  .group(:issue_id).count
    items = visible.map do |issue|
      { id: issue.id, subject: issue.subject, unread: unread_per_issue[issue.id].to_i, latest: latest[issue.id].to_i }
    end
    items.sort_by { |i| [i[:unread] > 0 ? 0 : 1, -i[:latest]] }.first(30)
  end

  def room_json(room, user)
    json = { id: room.id, name: room.display_name(user), is_direct: room.is_direct? }
    if room.is_direct?
      other = room.users.to_a.reject { |u| u.id == user.id }.first
      if other
        json[:other_user_id] = other.id
        json[:avatar] = chat_gravatar_url(other, 24)
      end
    end
    json
  end

  def message_json(message, replies = nil)
    {
      id: message.id,
      room_id: message.chat_room_id,
      issue_id: message.issue_id,
      parent_id: message.parent_id,
      user_id: message.user_id,
      author: (message.author ? message.author.name : '?'),
      avatar: chat_gravatar_url(message.author, 24),
      content: message.content.to_s,
      mine: (message.user_id == User.current.id),
      replies: replies.to_i,
      created_at: message.created_at&.strftime('%Y-%m-%d %H:%M')
    }
  end

  def notification_json(notif)
    # Subject is denormalised at creation time so polling never joins issues.
    {
      id: notif.id,
      issue_id: notif.issue_id,
      subject: notif.issue_subject,
      message: notif.message.to_s,
      url: (notif.issue_id ? issue_path(notif.issue_id) : nil),
      created_at: notif.created_at&.strftime('%Y-%m-%d %H:%M')
    }
  end
end
