# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# mac-notification-sys's errors are notify-rust's in macOS's default build
# only, so the file runs there and nowhere else.
return unless NotifySuite::NS

# notify-rust re-exports mac-notification-sys's error types in that build.
class TestMacosErrors < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  # notify-rust re-exports mac-notification-sys's three error types
  # (src/error.rs:9-10), so they keep a tree of their own, apart from
  # notify-rust's Error (docs/contributors/design/translation.md): a
  # MacOsError variant holds an ApplicationError or a NotificationError by
  # position, as Rust's pattern MacOsError::Application(error) reaches it.
  def test_mac_notification_sys_errors_keep_their_own_tree
    application = NotifyRust::ApplicationError
    notification = NotifyRust::NotificationError
    mac = NotifyRust::MacOsError

    assert_operator mac, :<, StandardError
    refute_operator mac, :<, NotifyRust::Error
    assert_operator application::AlreadySet, :<, application
    assert_operator notification::UnableToDeliver, :<, notification
    refute_respond_to application::CouldNotSet.new("a.b"), :name
    assert_equal ["a.b"], application::CouldNotSet.new("a.b").to_a
    assert_equal "Application 'a.b' can only be set once.", application::AlreadySet.new("a.b").message
    assert_equal %(Could not set application 'a.b', using default "com.apple.Terminal"),
      application::CouldNotSet.new("a.b").message
    assert_equal "Can not schedule notification in the past", notification::ScheduleInThePast.new.message
    assert_equal "Could not schedule notification", notification::UnableToSchedule.new.message
    assert_equal "Could not deliver notification", notification::UnableToDeliver.new.message
    held = application::AlreadySet.new("a.b")
    error = mac::Application.new(held)

    assert_equal held.message, error.message
    assert_same held, error.to_a.first
    error => NotifyRust::MacOsError::Application[NotifyRust::ApplicationError::AlreadySet[name]]
    assert_equal "a.b", name
    assert_equal "Could not deliver notification", mac::Notification.new(notification::UnableToDeliver.new).message
    assert_raises(TypeError) { mac::Application.new(notification::UnableToDeliver.new) }
    assert_raises(TypeError) { mac::Notification.new("Could not deliver notification") }
    assert_raises(TypeError) { application::AlreadySet.new(:x) }
  end

  # Each debugs as mac-notification-sys derives Debug, which Rust formats
  # from the value it rebuilds, since every one holds only text.
  def test_mac_notification_sys_errors_debug_as_mac_notification_sys_derives
    application = NotifyRust::ApplicationError
    notification = NotifyRust::NotificationError
    mac = NotifyRust::MacOsError

    assert_equal 'Application(AlreadySet("a.b"))', mac::Application.new(application::AlreadySet.new("a.b")).debug
    assert_equal "Notification(UnableToSchedule)", mac::Notification.new(notification::UnableToSchedule.new).debug
    assert_equal %(CouldNotSet("it's")), application::CouldNotSet.new("it's").debug
    assert_equal "ScheduleInThePast", notification::ScheduleInThePast.new.debug
    assert_equal "UnableToDeliver", notification::UnableToDeliver.new.debug
    assert_nil mac.new("other").debug
    assert_nil application.new("x").debug
  end

  # Raised by schedule_raw, the error is notify-rust's, wrapping
  # mac-notification-sys's, which notify-rust keeps private: its variant's
  # class, its text, and the Debug text notify-rust formats.
  def test_a_mac_notification_sys_error_keeps_its_debug_text
    error = assert_raises(NotifyRust::Error::MacNotificationSys) do
      NotifyRust::Notification.new.summary("too late").schedule_raw(0.0)
    end

    assert_equal NotifyRust::Error::MacNotificationSys, error.class
    assert_equal "Can not schedule notification in the past", error.message
    assert_equal "Error { kind: MacNotificationSys(Notification(ScheduleInThePast)) }", error.debug
  end
end
