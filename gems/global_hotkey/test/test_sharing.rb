# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension loads once ferro-global_hotkey is loaded and
# fails without it: the system's loader gives it the copy of global-hotkey
# that ferro-global_hotkey put in the process, and it calls global-hotkey's
# code there, so the process has one event handler
# (gems/global_hotkey/docs/contributors/design.md, "A gem that uses
# ferro-global_hotkey"). test/desktop/test_manager_sharing.rb shares a
# manager, and test/slow/test_linux_event_sharing.rb the channel.
class TestSharing < Minitest::Test
  include HotkeySuite

  private def with_dependent(script)
    in_child("require #{DependentExtension.path.dump}\n#{script}").first
  end

  def test_the_extension_runs_on_global_hotkey_once_ferro_global_hotkey_is_loaded
    assert_equal "shift+alt+KeyQ", with_dependent(%(FerroGlobalHotkeyDependent.written("Alt+Shift+Q")))
  end

  # ferro-magnus puts every library but global-hotkey's in the process.
  def test_the_extension_without_ferro_global_hotkey_finds_no_global_hotkey
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    _, errors, status = Open3.capture3(UNBUNDLED.merge("PATH" => HotkeySuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/magnus"\nrequire #{DependentExtension.path.dump}))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-global_hotkey's.
  def test_the_extension_imports_the_library_ferro_global_hotkey_carries
    assert_includes File.binread(DependentExtension.path), HotkeySuite.dylib
  end

  # global-hotkey keeps the first handler set and ignores the rest
  # (src/lib.rs:112-124), whichever gem set it.
  def test_global_hotkey_ignores_the_extensions_handler_once_ruby_set_one
    first, second = with_dependent(<<~RUBY)
      Ferro::GlobalHotkey::GlobalHotKeyEvent.set_event_handler { |_| }
      [FerroGlobalHotkeyDependent.handle, FerroGlobalHotkeyDependent.handled]
    RUBY

    refute first, "global-hotkey kept a second handler"
    assert_equal 0, second
  end

  # The thread that calls Ruby's handler starts only for a handler
  # global-hotkey kept, so none waits for events that never come.
  def test_global_hotkey_ignores_rubys_handler_once_the_extension_set_one
    kept, thread = with_dependent(<<~RUBY)
      kept = FerroGlobalHotkeyDependent.handle
      event = Ferro::GlobalHotkey::GlobalHotKeyEvent
      event.set_event_handler { |_| }
      [kept, event.instance_variable_get(:@handler_thread).inspect]
    RUBY

    assert kept, "global-hotkey ignored the first handler"
    assert_equal "nil", thread
  end
end
