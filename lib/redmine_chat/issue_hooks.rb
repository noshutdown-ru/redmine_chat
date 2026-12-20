# frozen_string_literal: true

module RedmineChat
  # Creates chat notifications when issues are created or updated.
  class IssueHooks < Redmine::Hook::Listener
    def controller_issues_new_after_save(context = {})
      notify(context[:issue], created: true)
    end

    def controller_issues_edit_after_save(context = {})
      notify(context[:issue], created: false)
    end

    private

    def notify(issue, created:)
      return unless issue

      recipients = []
      recipients << issue.assigned_to if issue.respond_to?(:assigned_to)
      recipients << issue.author if issue.respond_to?(:author)
      recipients.concat(issue.watcher_users.to_a) if issue.respond_to?(:watcher_users)

      recipients = recipients.compact.uniq.select do |u|
        u.is_a?(User) && u.active? && u.id != User.current.id
      end
      return if recipients.empty?

      verb = created ? 'created' : 'updated'
      text = "Issue ##{issue.id} #{verb}"

      recipients.each do |user|
        ChatNotification.create(
          user_id: user.id,
          issue_id: issue.id,
          issue_subject: issue.subject,
          message: text,
          read: false
        )
      end
    rescue => e
      Rails.logger.error("[redmine_chat] issue notify failed: #{e.message}") if defined?(Rails)
    end
  end
end
