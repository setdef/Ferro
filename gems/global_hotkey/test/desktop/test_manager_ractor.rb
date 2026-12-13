# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# Linux's managers cross to other Ractors in test_linux_manager.rb, against
# its private X server, so this file runs on macOS and Windows.
return if HotkeySuite::PLATFORM == :linux

# Registering real hotkeys with the real system, for the managers of macOS
# and Windows that Ractors may share.
class TestManagerRactor < Minitest::Test
  include HotkeySuite

  # macOS's manager is Send and Sync (macos/mod.rs:47-48) and not Clone, so
  # a frozen one is shareable and another Ractor gets the object itself.
  # Windows' holds an HWND, a raw pointer (windows/mod.rs:25-27), and so is
  # neither Send nor Sync: Ruby cannot make it shareable, and it crosses
  # to no Ractor, frozen or not (docs/contributors/design/translation.md,
  # "Sending to another Ractor"). Linux's is in test/test_linux_manager.rb.
  def test_a_frozen_manager_crosses_to_another_ractor_only_where_the_crate_lets_it
    (unfrozen, outcome), = in_child(<<~RUBY)
      manager = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      unfrozen = begin
        Ractor.new { Ractor.receive }.send(manager)
        "sent"
      rescue TypeError, Ractor::Error
        "refused"
      end
      shared = begin
        Ractor.make_shareable(manager)
        Ractor.new(manager) { |shared| [shared.object_id, Ractor.shareable?(shared)] }.value
          .then { |id, shareable| ["shared", id == manager.object_id, shareable] }
      rescue Ractor::Error => e
        ["unshareable", e.message]
      end
      [unfrozen, shared]
    RUBY

    assert_equal "refused", unfrozen
    if PLATFORM == :windows
      assert_equal "unshareable", outcome.first
      assert_match(/\Acan not make shareable object for #<Ferro::GlobalHotkey::Native::Manager/, outcome.last)
    else
      assert_equal ["shared", true, true], outcome
    end
  end
end
