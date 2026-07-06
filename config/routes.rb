# frozen_string_literal: true

# Routes for the Redmine Chat plugin.
get    'chat',                        to: 'chat#index',            as: 'chat'
get    'chat/room/:room_id',          to: 'chat#index',            as: 'chat_room'
post   'chat/rooms',                  to: 'chat#create_room',      as: 'chat_rooms'
post   'chat/room/:room_id/messages', to: 'chat#create_message',   as: 'chat_messages'
post   'chat/room/:room_id/read',     to: 'chat#mark_read',        as: 'chat_mark_read'
get    'chat/poll',                   to: 'chat#poll',             as: 'chat_poll'
post   'chat/notifications/:id/read', to: 'chat#read_notification', as: 'chat_read_notification'
