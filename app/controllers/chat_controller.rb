# frozen_string_literal: true

class ChatController < ApplicationController
  before_action :require_login
  accept_api_auth :poll

  # Main chat page.
  def index
    load_rooms
    @active_room =
      if params[:room_id].present?
        @rooms.detect { |r| r.id == params[:room_id].to_i }
      else
        @rooms.first
      end
    @members = User.active.where.not(id: User.current.id).sorted.to_a

    if @active_room
      @messages = @active_room.chat_messages.includes(:author).order(:id).to_a.last(100)
      mark_room_read(@active_room, @messages.last&.id.to_i)
    else
      @messages = []
    end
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
      redirect_to chat_room_path(room_id: room.id)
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
      mark_room_read(room, message.id)
    end

    respond_to do |format|
      format.json { render json: (message ? message_json(message) : {}) }
      format.html { redirect_to chat_room_path(room_id: room.id) }
    end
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

  # Lightweight JSON endpoint polled by the browser.
  def poll
    user = User.current
    memberships = ChatRoomUser.where(user_id: user.id).to_a

    unread = 0
    per_room = {}
    memberships.each do |m|
      count = ChatMessage.where(chat_room_id: m.chat_room_id)
                         .where('id > ? AND user_id <> ?', m.last_read_message_id.to_i, user.id)
                         .count
      next if count.zero?

      unread += count
      per_room[m.chat_room_id] = count
    end

    notifications = ChatNotification.where(user_id: user.id, read: false).order(id: :desc).limit(20).to_a

    data = {
      unread_messages: unread,
      unread_per_room: per_room,
      unread_notifications: notifications.size,
      notifications: notifications.map { |n| notification_json(n) }
    }

    if params[:room_id].present? && (room = accessible_room(params[:room_id]))
      since = params[:since_id].to_i
      msgs = room.chat_messages.includes(:author).where('id > ?', since).order(:id).limit(200).to_a
      data[:messages] = msgs.map { |m| message_json(m) }
      mark_room_read(room, msgs.last.id) if msgs.any?
    end

    render json: data
  end

  private

  def load_rooms
    room_ids = ChatRoomUser.where(user_id: User.current.id).pluck(:chat_room_id)
    @rooms = ChatRoom.where(id: room_ids).order(Arel.sql('is_direct ASC, name ASC')).to_a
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

  def message_json(message)
    {
      id: message.id,
      room_id: message.chat_room_id,
      user_id: message.user_id,
      author: (message.author ? message.author.name : '?'),
      content: message.content.to_s,
      mine: (message.user_id == User.current.id),
      created_at: message.created_at&.strftime('%Y-%m-%d %H:%M')
    }
  end

  def notification_json(notif)
    issue = notif.issue_id ? Issue.visible.find_by(id: notif.issue_id) : nil
    {
      id: notif.id,
      issue_id: notif.issue_id,
      subject: issue&.subject,
      message: notif.message.to_s,
      url: (issue ? issue_path(issue) : nil),
      created_at: notif.created_at&.strftime('%Y-%m-%d %H:%M')
    }
  end
end
