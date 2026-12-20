# frozen_string_literal: true

namespace :redmine_chat do
  desc 'Purge chat history older than each channel retention setting'
  task purge: :environment do
    total = 0
    ChatRoom.where.not(retention_days: [nil, 0]).find_each do |room|
      cutoff = room.retention_days.days.ago
      loop do
        ids = ChatMessage.where(chat_room_id: room.id)
                         .where('created_at < ?', cutoff)
                         .limit(500).ids
        break if ids.empty?

        ChatMessageReaction.where(chat_message_id: ids).delete_all
        ChatMessage.where(id: ids).delete_all
        total += ids.size
      end
    end
    puts "redmine_chat: purged #{total} messages"
  end
end
