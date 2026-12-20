# frozen_string_literal: true

module RedmineChat
  # Injects the chat assets and a small config object into the <head> of every
  # page, so the unread badge / sound / desktop notifications work everywhere.
  class Hooks < Redmine::Hook::ViewListener
    def view_layouts_base_html_head(context = {})
      return '' unless User.current.logged?

      settings = Setting.plugin_redmine_chat || {}
      base     = Redmine::Utils.relative_url_root.to_s

      cfg = {
        pollUrl:        "#{base}/chat/poll",
        chatUrl:        "#{base}/chat",
        pollInterval:   (settings['poll_interval'].presence || '8000').to_i,
        soundEnabled:   settings['sound_enabled'].to_s != '0',
        desktopEnabled: settings['desktop_enabled'].to_s != '0',
        currentUserId:  User.current.id
      }

      vc = context[:controller].view_context
      out = +''
      out << vc.stylesheet_link_tag('redmine_chat', plugin: 'redmine_chat')
      out << %(\n<script>window.RedmineChatConfig = #{cfg.to_json};</script>\n)
      out << vc.javascript_include_tag('redmine_chat', plugin: 'redmine_chat', defer: true)
      out.html_safe
    rescue => e
      Rails.logger.error("[redmine_chat] head hook failed: #{e.message}") if defined?(Rails)
      ''
    end

    # Floating chat widget (launcher + side window), rendered at the end of
    # every logged-in page except /chat itself, which renders the same UI
    # full-page.
    def view_layouts_base_body_bottom(context = {})
      controller = context[:controller]
      return '' unless controller && User.current.logged?
      return '' if controller.controller_name == 'chat' && controller.action_name == 'index'

      controller.send(:render_to_string, partial: 'chat/widget')
    rescue => e
      Rails.logger.error("[redmine_chat] widget hook failed: #{e.message}") if defined?(Rails)
      ''
    end
  end
end
