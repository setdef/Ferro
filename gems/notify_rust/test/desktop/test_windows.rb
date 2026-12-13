# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Toasts are Windows', so the file runs there and nowhere else.
return unless NotifySuite::PLATFORM == :windows

# Windows toasts, through tauri-winrt-notification. Whether a CI runner's
# session shows toasts is unknown, so the test accepts a shown toast or
# notify-rust's own error for one that cannot show, and never waits: a
# wait blocks until a person answers.
class TestWindows < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def test_show_returns_a_handle_that_reaches_its_notification_or_raises_msg
    handle = NotifyRust::Notification.new.summary("ferro-notify_rust test").timeout(0).show

    assert_kind_of NotifyRust::NotificationHandle, handle
    assert_equal "ferro-notify_rust test", handle.summary
    assert_same handle, handle.body("changed")
    assert_equal "changed", handle.body
    assert_predicate handle.summary, :frozen?
    assert_raises(FrozenError) { handle.actions << "x" }
    assert_match(/\ANotificationHandle \{ notification: Notification \{ /, handle.debug)
  rescue NotifyRust::Error::Msg => e
    refute_empty e.message
  end

  # Rust drops the handle at the end of its scope, so the end of show's
  # block takes notify-rust's handle out, and every later call raises
  # IOError, as a closed IO does. No wait runs: one blocks for a person.
  def test_the_end_of_shows_block_uses_the_handle_up
    kept = NotifyRust::Notification.new.summary("ferro-notify_rust test").timeout(0).show { |handle| handle }
    error = assert_raises(IOError) { kept.summary }

    assert_equal "Ferro::NotifyRust::NotificationHandle consumed by Builder#show", error.message
    assert_raises(IOError) { kept.debug }
    assert_raises(IOError) { kept.wait_for_action { |action| action } }
  rescue NotifyRust::Error::Msg => e
    refute_empty e.message
  end
end
