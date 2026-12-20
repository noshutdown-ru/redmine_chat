# frozen_string_literal: true

module RedmineChat
  module ChatHelper
    def chat_gravatar_url(user, size = 24)
      return nil unless user.is_a?(User)
      return nil unless Setting.gravatar_enabled?

      default = Setting.gravatar_default.presence || 'identicon'
      hash = Digest::MD5.hexdigest(user.mail.to_s.downcase.strip)
      "https://gravatar.com/avatar/#{hash}?size=#{size}&d=#{default}&rating=PG"
    end

    # Notification policy. scopes: array of [scope_type, scope_id] ordered
    # from most specific (thread) to most general (room / issue). Muting any
    # scope silences the notification; the user default level then applies
    # ('all' | 'mentions' | 'none'), with DMs always notifying unless muted.
    def chat_notify_allowed?(user_id, scopes, mentioned: false, dm: false)
      scopes.each do |type, id|
        return false if ChatMute.muted?(user_id, type, id)
      end
      return true if dm
      level = ChatUserPref.level_for(user_id)
      return false if level == 'none'
      return mentioned if level == 'mentions'

      true
    end

    # "@g:name" mentions resolve to all active members of a Redmine group.
    # Tokens are matched case-insensitively against the group name with
    # underscores treated as spaces (or its parameterized form).
    def mentioned_group_users(content)
      tokens = content.to_s.scan(/@g:([a-zA-Z0-9_-]+)/).flatten
      return [] if tokens.empty?

      groups = Group.where(status: 1).to_a
      tokens.flat_map do |t|
        norm = t.tr('_', ' ').downcase
        groups.select do |g|
          g.lastname.to_s.downcase == norm || g.lastname.to_s.parameterize == t.downcase
        end
      end.uniq.flat_map { |g| g.users.to_a.select { |u| u.is_a?(User) && u.active? } }
    end

    # "@r:role" mentions resolve to project members having the role. Only
    # meaningful inside an issue chat (roles are project-scoped).
    def mentioned_role_users(content, project)
      tokens = content.to_s.scan(/@r:([a-zA-Z0-9_-]+)/).flatten
      return [] if tokens.empty? || project.blank?

      norm_tokens = tokens.map(&:downcase)
      role_ids = Role.all.select do |r|
        norm_tokens.include?(r.name.downcase.tr(' ', '_')) || norm_tokens.include?(r.name.parameterize)
      end.map(&:id)
      return [] if role_ids.empty?

      Member.joins(:member_roles).where(project_id: project.id, member_roles: { role_id: role_ids })
            .map(&:user).select { |u| u.is_a?(User) && u.active? }
    end

    # Resolve "@login" mentions to active users mentioned in the content.
    # scope_users defaults to all active users; pass a narrower set where the
    # conversation itself is private (e.g. room members only).
    def mentioned_users(content, scope_users = nil)
      logins = content.to_s.scan(/@([a-zA-Z0-9_.-]+)/).flatten
      return [] if logins.empty?

      candidates = (scope_users || User.active.to_a).select { |u| u.is_a?(User) && u.active? }
      logins.filter_map do |login|
        candidates.find { |u| u.login.casecmp?(login) }
      end.uniq
    end
  end
end
