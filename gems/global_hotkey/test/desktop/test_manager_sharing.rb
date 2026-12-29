# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension takes a manager ferro-global_hotkey made as
# global-hotkey's, where magnus would raise TypeError for one whose type
# record were the gem's extension's (docs/contributors/adr/010.md).
class TestManagerSharing < Minitest::Test
  include HotkeySuite

  def setup
    require_x_server if PLATFORM == :linux
  end

  # The hotkey the extension registers is one the manager holds, so the gem
  # can't register it again, and can unregister it.
  def test_the_extension_registers_with_a_manager_ferro_global_hotkey_made
    (id, refused, unregistered), = in_child(<<~RUBY)
      require #{DependentExtension.path.dump}
      G = Ferro::GlobalHotkey
      manager = G::GlobalHotKeyManager.new
      hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F18")
      id = FerroGlobalHotkeyDependent.register(manager.instance_variable_get(:@manager), hotkey.to_s)
      refused = begin
        manager.register(hotkey)
      rescue G::Error::AlreadyRegistered => e
        e.class.name
      end
      [id == hotkey.id, refused, manager.unregister(hotkey).inspect]
    RUBY

    assert id
    assert_equal "Ferro::GlobalHotkey::Error::AlreadyRegistered", refused
    assert_equal "nil", unregistered
  end
end
