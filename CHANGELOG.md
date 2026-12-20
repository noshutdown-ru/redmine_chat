# Changelog

## 1.0.4 (2026-12-20)

### Changed
- CI split by branch: tests run on pull requests (validation before merge);
  pushes to main/master go straight to the changelog-driven release.
- Release workflow no longer reruns the test suite — merged code is already
  validated in the PR.
- Tests run against the plugin checkout path directly (no symlink indirection)
  and the plugin link step asserts the test directory exists.

## 1.0.3 (2026-12-20)

### Fixed
- CI: the plugin test helper now locates the Redmine checkout for both
  layouts — inside a Redmine tree (dev/docker) and as a standalone sibling
  checkout (GitHub Actions).

## 1.0.2 (2026-12-20)

### Fixed
- CI: the plugin test runner now points at the plugin's checkout path directly
  instead of going through the symlink, and the link step asserts the test
  directory exists (previous runs died with a LoadError before any test ran).

## 1.0.1 (2026-12-20)

### Fixed
- CI: `config/database.yml` is written before `bundle install`, so the
  PostgreSQL adapter gem (`pg`) is actually installed (previous builds fell
  back to sqlite and crashed on boot).

### Changed
- Release pipeline is changelog-driven: pushing to main runs the test suite,
  then takes the version and release notes from the newest CHANGELOG section,
  creates the git tag, and publishes a GitHub release with the installable
  plugin zip. Already-released versions are skipped automatically.

## 1.0.0 (2026-12-20)

### Added
- Chat drawer on every page: docked side window opened from an edge handle
  (pushes page content aside, drawer and inner columns drag-resizable).
  Opening an issue's page points the drawer at that issue's chat, with a link
  to open the issue itself in a new tab.
- Threads: reply to any message; threads open as an extra split-view column or
  in a separate pop-out window; replies notify thread participants.
- Message reactions: pick from the emoji picker (plus custom emojis), toggle by
  clicking a chip, balloon animation on reaction, grouped counts with
  hover tooltips.
- Emoji picker for messages with a built-in unicode set; admins can upload
  custom emojis (Administration → Custom emoji) usable as `:name:` codes.
- Mentions: `@login` for users everywhere, `@g:group` for Redmine groups
  everywhere, `@r:role` for project roles in issue chats — with autocomplete;
  group/role mentions notify all matching members.
- Notification policy: per-user default level (All / Mentions only / Muted) and
  per-conversation mutes (channel, DM, issue chat, thread); DMs always notify
  unless muted; notifications clear when the conversation is viewed.
- Channels: leave/unsubscribe button; admin management page
  (Administration → Chat channels) with rename, per-channel history retention
  (unlimited / 30d / 180d / 1y / 5y / 10y, enforced by `redmine_chat:purge`
  rake task) and full-history deletion.
- Presence: online dots from the polling heartbeat, no extra requests.
- Message polish: avatars (gravatar with initials fallback), day separators,
  auto-linking of URLs, `#123` issue references and `@mentions`.
- Chat hub: `/chat` redesigned as the full-page version of the drawer UI with
  channel creation and people search.

### Fixed
- Plugin assets 404 on Redmine 7 (Propshaft digest URLs) — sound, badges and
  live updates now actually load; head-injected scripts load with `defer`.
- Security: `/chat/users` no longer exposes full user records (was leaking
  password hashes via a block-binding mistake); response is limited to
  id/name/login/avatar/online.
- Thread replies now notify participants (previously silently skipped) and
  count toward unread state.
- Pending notifications clear when the conversation is viewed, even if no new
  messages arrive; badge no longer stays red forever.
- Send forms work without JavaScript as a fallback (server-side posting).

### Performance
- Tail reads use keyset queries (`id > since LIMIT n`) — history size no longer
  affects page load.
- Per-poll unread counts batched into a single indexed GROUP BY query.
- Notification subjects denormalized onto the notification row; polling no
  longer joins `issues`.
- Presence heartbeats ride the existing poll; reaction/grouped data rides
  poll responses.

### Changed
- Requires Redmine 5.0+; verified on Redmine 7.0 (Rails 8.1).
- Per-issue chat uses issue visibility for permissions (no core model patch).
- `/chat/poll` also returns `rooms`, `issues`, `online`, `pref`, `mutes` and
  grouped `reactions` for the client UI.

### CI
- GitHub Actions workflow running the test suite against Redmine 7.0-stable
  with PostgreSQL 17.
- Test suite covering models, notification policy, reactions, threads,
  mentions, channels admin, emoji upload and endpoint security (37 tests).
