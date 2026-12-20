# frozen_string_literal: true

# Locate the Redmine checkout and load its test helper.
# - Inside a Redmine checkout (docker/dev): plugins/redmine_chat
# - Standalone CI checkout: sibling of this repo (redmine/)
plugin_root = File.expand_path('..', __dir__)
redmine_root =
  if File.basename(File.dirname(plugin_root)) == 'plugins'
    File.expand_path('../..', plugin_root)
  else
    File.expand_path('../redmine', plugin_root)
  end

require File.expand_path('test/test_helper', redmine_root)
