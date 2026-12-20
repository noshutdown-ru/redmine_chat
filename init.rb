# frozen_string_literal: true

# Redmine Chat
# Fast chat between Redmine users + notifications about issue updates.
# Uses native browser features: desktop Notifications API, Web Audio sound,
# an unread count badge on the top menu and the page title.

Redmine::Plugin.register :redmine_chat do
  name        'Redmine Chat'
  author      'noshutdown.ru'
  description 'A fast chat for Redmine users with real-time-style polling, unread count badges, sound and native desktop notifications, plus automatic notifications about issue updates.'
  version     '1.0.1'
  url         'https://github.com/noshutdown-ru/redmine_chat'
  author_url  'https://noshutdown.ru/'

  # Compatible with the latest Redmine 6.x line (and 5.x).
  requires_redmine version_or_higher: '5.0.0'

  settings(
    default: {
      'poll_interval'   => '8000', # milliseconds between polls
      'sound_enabled'   => '1',
      'desktop_enabled' => '1'
    },
    partial: 'settings/redmine_chat_settings'
  )

  # Top-menu entry (with a class so the JS can attach the unread badge).
  menu :top_menu, :redmine_chat,
       { controller: 'chat', action: 'index' },
       caption: :label_chat,
       html: { class: 'redmine-chat-menu' },
       if: proc { User.current.logged? }

  menu :admin_menu, :redmine_chat_emojis,
       { controller: 'chat', action: 'emojis' },
       caption: :label_chat_custom_emoji

  menu :admin_menu, :redmine_chat_channels,
       { controller: 'chat', action: 'channels' },
       caption: :label_chat_channels
end

# Load hooks (asset injection + issue notifications).
require File.expand_path('../lib/redmine_chat/hooks', __FILE__)
require File.expand_path('../lib/redmine_chat/issue_hooks', __FILE__)
