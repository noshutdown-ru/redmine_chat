# Redmine Chat

A fast chat for Redmine users, plus automatic notifications about issue updates.

Uses **native browser features** for notifications:
- **Desktop notifications** via the browser Notification API.
- **Sound** on new messages via the Web Audio API (no audio file needed).
- **Unread count badge** on the top-menu "Chat" link and in the page title (e.g. `(3) Redmine`).

Compatible with the latest **Redmine 6.x** line (and Redmine 5.x).

---

## Features

- **Direct (1:1) and group conversations** between Redmine users.
- **Near real-time messaging** using lightweight AJAX polling (works on any Redmine setup, no WebSocket/ActionCable configuration required).
- **Unread badges**: total on the top menu + per-conversation badges in the sidebar.
- **Sound** when a new message or notification arrives.
- **Native desktop notifications** (with click-through to the related issue).
- **Issue update notifications**: when an issue is created or updated, its author, assignee and watchers get a chat notification.
- Configurable poll interval, sound on/off, desktop notifications on/off.

---

## Installation

1. Copy the `redmine_chat` folder into your Redmine `plugins/` directory:

   ```
   <redmine_root>/plugins/redmine_chat
   ```

2. Install / migrate the database (creates the chat tables):

   ```bash
   bundle exec rake redmine:plugins:migrate RAILS_ENV=production
   ```

3. Restart Redmine (Puma/Passenger/Unicorn or your web server).
   On boot Redmine copies the plugin assets to `public/plugin_assets/redmine_chat`.

---

## Usage

- Click **Chat** in the top menu.
- Start a **direct message** by picking a user, or create a **group** by naming it and selecting members.
- Type a message and press **Enter** to send (**Shift+Enter** for a new line).
- New messages appear automatically; a sound plays and the unread badge updates.
- When someone creates or updates an issue you are involved in (author / assignee / watcher), you get a chat notification with a sound and a native desktop notification that links to the issue.

> The first time, your browser will ask permission to show desktop notifications. Allow it to get native pop-ups.

---

## Configuration

**Administration -> Plugins -> Redmine Chat -> Configure**:

- **Poll interval (ms)** - how often the browser checks for new messages/notifications (default 8000).
- **Play a sound on new message** - toggle the Web Audio beep.
- **Show native desktop notifications** - toggle the browser Notification API pop-ups.

---

## How it works

- A view hook (`lib/redmine_chat/hooks.rb`) injects the CSS/JS and a small config
  object on every page, so badges/sound/notifications work workspace-wide.
- The browser polls `GET /chat/poll` for unread counts, new notifications, and
  (on the chat page) new messages for the open conversation.
- Issue notifications are created by listener hooks
  (`lib/redmine_chat/issue_hooks.rb`) on issue create/update.

---

## Data model

- `chat_rooms` - conversations (direct or group).
- `chat_room_users` - membership + per-user last-read marker (for unread counts).
- `chat_messages` - the messages.
- `chat_notifications` - per-user issue notifications.

---

## File structure

```
redmine_chat/
|-- init.rb
|-- README.md
|-- config/
|   |-- routes.rb
|   `-- locales/ (en.yml, ru.yml)
|-- db/migrate/ (4 migrations)
|-- app/
|   |-- models/ (chat_room, chat_room_user, chat_message, chat_notification)
|   |-- controllers/chat_controller.rb
|   `-- views/
|       |-- chat/index.html.erb
|       `-- settings/_redmine_chat_settings.html.erb
|-- lib/redmine_chat/ (hooks.rb, issue_hooks.rb)
`-- assets/
    |-- javascripts/redmine_chat.js
    `-- stylesheets/redmine_chat.css
```

---

## Uninstall

1. Roll back the plugin migrations (optional, drops the chat tables):

   ```bash
   bundle exec rake redmine:plugins:migrate NAME=redmine_chat VERSION=0 RAILS_ENV=production
   ```

2. Remove the `plugins/redmine_chat` folder and restart Redmine.

## License

MIT.
