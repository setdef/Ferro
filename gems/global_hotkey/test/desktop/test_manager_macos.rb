# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# Carbon's lock and handler, which only macOS has, so the file runs there
# and nowhere else.
return unless HotkeySuite::PLATFORM == :macos

# Registering real hotkeys with Carbon, in children, since a manager
# registers them with the whole session.
class TestManagerMacos < Minitest::Test
  include HotkeySuite

  # A frozen manager shared between Ractors reaches Carbon from each, and
  # Carbon's RegisterEventHotKey is not thread safe (CarbonEvents.h), so the
  # gem takes one lock in the process around every call that reaches Carbon
  # (carbon.rs). The
  # test build's probe counts the calls inside the lock and the most there
  # were at once; two Ractors that register and unregister together must
  # never be seen in Carbon together. Removing the lock makes the peak 2.
  #
  # The child builds one hotkey before it starts the Ractors. The first
  # instance of a Data subclass makes Ruby 4.1 write the class's member
  # tables onto it, and two Ractors that build their first instances
  # together can read them half written and fail with "corrupted struct"
  # (CI run 46662098195). That race is Ruby's, not this test's subject.
  def test_macos_ractors_sharing_a_manager_call_carbon_one_at_a_time
    (entries, peak, results), = in_child(<<~RUBY)
      g = Ferro::GlobalHotkey
      native = g.const_get(:Native)
      g::Hotkey::HotKey.new(g::Hotkey::Modifiers::ALT, g::Hotkey::Code::F17)
      manager = Ractor.make_shareable(g::GlobalHotKeyManager.new)
      native.__send__(:carbon_probe_reset)
      ractors = [g::Hotkey::Code::F17, g::Hotkey::Code::F18].map do |code|
        Ractor.new(manager, code) do |shared, key|
          Ractor.receive
          mods = Ferro::GlobalHotkey::Hotkey::Modifiers
          hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, key)
          Array.new(50) { [shared.register(hotkey), shared.unregister(hotkey)] }.flatten.uniq
        end
      end
      ractors.each { |ractor| ractor.send(:go) }
      results = ractors.map(&:value)
      entries, peak = native.__send__(:carbon_probe)
      [entries, peak, results]
    RUBY

    assert_equal [[nil], [nil]], results, "every call answered"
    assert_equal 200, entries, "the probe saw each call"
    assert_equal 1, peak, "two calls were inside Carbon's lock at once"
  end

  # global-hotkey passes each manager's state to Carbon as its handler's data
  # (macos/mod.rs:69-76), so a second manager, made while the first lives,
  # installs a handler of its own where Carbon refused the same handler twice.
  def test_macos_a_second_manager_installs_its_own_handler
    assert_instance_of GlobalHotkey::GlobalHotKeyManager, GlobalHotkey::GlobalHotKeyManager.new
  end
end
