# frozen_string_literal: true

module RedmineChat
  # Injects the chat assets and a small config object into the <head> of every
  # page, so the unread badge / sound / desktop notifications work everywhere.
  class Hooks < Redmine::Hook::ViewListener
    def view_layouts_base_html_head(context = {})
      return '' unless User.current.logged?

      settings   = Setting.plugin_redmine_chat || {}
      base       = Redmine::Utils.relative_url_root.to_s
      asset_base = "#{base}/plugin_assets/redmine_chat"

      cfg = {
        pollUrl:        "#{base}/chat/poll",
        chatUrl:        "#{base}/chat",
        pollInterval:   (settings['poll_interval'].presence || '8000').to_i,
        soundEnabled:   settings['sound_enabled'].to_s != '0',
        desktopEnabled: settings['desktop_enabled'].to_s != '0',
        currentUserId:  User.current.id
      }

      out = +''
      out << %(<link rel="stylesheet" href="#{asset_base}/stylesheets/redmine_chat.css">\n)
      out << %(<script>window.RedmineChatConfig = #{cfg.to_json};</script>\n)
      out << %(<script src="#{asset_base}/javascripts/redmine_chat.js" defer></script>\n)
      out.html_safe
    rescue => e
      Rails.logger.error("[redmine_chat] head hook failed: #{e.message}") if defined?(Rails)
      ''
    end
  end
end
