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

  # The hotkey one side registers is one the manager holds, so the other
  # can't register it again, and can unregister it.
  private def shared_by(manager, register)
    in_child(<<~RUBY).first
      require #{DependentExtension.path.dump}
      G = Ferro::GlobalHotkey
      manager = #{manager}
      hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F18")
      #{register}
      refused = begin
        manager.register(hotkey)
      rescue G::Error::AlreadyRegistered => e
        e.class.name
      end
      [manager.class.name, refused, manager.unregister(hotkey).inspect]
    RUBY
  end

  EXPECTED = ["Ferro::GlobalHotkey::GlobalHotKeyManager", "Ferro::GlobalHotkey::Error::AlreadyRegistered", "nil"].freeze

  def test_the_extension_registers_with_a_manager_ferro_global_hotkey_made
    assert_equal EXPECTED,
      shared_by("G::GlobalHotKeyManager.new", "FerroGlobalHotkeyDependent.register(manager, hotkey)")
  end

  def test_ferro_global_hotkey_registers_with_a_manager_the_extension_made
    assert_equal EXPECTED, shared_by("FerroGlobalHotkeyDependent.manager", "manager.register(hotkey)")
  end
end
