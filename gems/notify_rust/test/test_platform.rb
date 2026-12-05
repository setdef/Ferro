# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# notify-rust compiles some items for one platform only, and the gem
# defines each exactly where the extension's cfg says, so respond_to? and
# defined? answer.
class TestPlatform < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  # Whether this is macOS built with preview-macos-un, whose API differs
  # from macOS's default (src/lib.rs:183-204).
  UN = PLATFORM == :macos && NotifyRust::FEATURES.include?("preview-macos-un")

  # Whether this is Linux built with zbus, notify-rust's default z, which
  # alone compiles its async API there (src/notification.rs:547-565).
  ZBUS = PLATFORM == :linux && NotifyRust::FEATURES.include?("z")

  def test_linux_items_exist_only_on_linux
    linux = PLATFORM == :linux
    notification = NotifyRust::Notification.new

    %i[hint hints image_data image].each do |name|
      assert_equal linux, notification.respond_to?(name), name
    end
    assert_equal ZBUS, notification.respond_to?(:show_async_at_bus)
    assert_equal ZBUS || UN, notification.respond_to?(:show_async)
    %i[get_capabilities get_server_information handle_action dbus_stack].each do |name|
      assert_equal linux, NotifyRust.respond_to?(name), name
    end
    %i[Image DbusStack Version SPEC_VERSION].each do |name|
      assert_equal linux, NotifyRust.const_defined?(name, false), name
    end
    assert_equal ZBUS || UN, NotifyRust.const_defined?(:Future, false)
    assert_equal linux, NotifyRust::Hint.const_defined?(:ImageData, false)
    assert_equal ZBUS, NotifyRust::NotificationHandle.method_defined?(:wait_for_action_async)
    assert_equal ZBUS || UN, NotifyRust::NotificationHandle.method_defined?(:close_async)
    %i[close update].each do |name|
      assert_equal linux || UN, NotifyRust::NotificationHandle.method_defined?(name), name
    end
  end

  # notify-rust's Linux handle has an id of its own, the server's
  # (src/xdg/mod.rs:319-327), which shadows Notification's id(u32) setter
  # its Deref reaches. Windows' handle has none (src/windows.rs:109-144),
  # so there id is that setter, through Deref; macOS's handle has neither.
  def test_a_handles_id_is_the_servers_on_linux_and_the_setter_on_windows
    owner = NotifyRust::NotificationHandle.method_defined?(:id) && NotifyRust::NotificationHandle.instance_method(:id)

    case PLATFORM
    when :linux then assert_equal [NotifyRust::NotificationHandle, 0], [owner.owner, owner.arity]
    when :windows then assert_equal [NotifyRust::Builder, 1], [owner.owner, owner.arity]
    else UN ? assert_equal([NotifyRust::NotificationHandle, 0], [owner.owner, owner.arity]) : refute(owner)
    end
  end

  def test_macos_items_exist_only_on_macos
    macos = PLATFORM == :macos

    %i[schedule schedule_raw reply close_button actions_label].each do |name|
      assert_equal macos, NotifyRust::Notification.method_defined?(name), name
    end
    %i[set_application get_bundle_identifier_or_default].each do |name|
      assert_equal macos, NotifyRust.respond_to?(name), name
    end
    # notify-rust exports NsNotificationExt and an error type it names
    # MacOsError only on macOS, mac-notification-sys's two others only
    # without preview-macos-un (src/lib.rs:197-198, src/error.rs:9-13).
    %i[NsNotificationExt MacOsError].each do |name|
      assert_equal macos, NotifyRust.const_defined?(name, false), name
    end
    %i[ApplicationError NotificationError].each do |name|
      assert_equal macos && !UN, NotifyRust.const_defined?(name, false), name
    end
    # The default macOS handle does not dereference to its notification;
    # UNUserNotificationCenter's does (src/macos/unusernotifications.rs:211-223).
    %i[reply close_button actions_label schedule schedule_raw].each do |name|
      assert_equal UN, NotifyRust::NotificationHandle.method_defined?(name), name
    end
  end

  # What only preview-macos-un compiles exists only in a build with it
  # (src/lib.rs:183-204, src/macos/mod.rs:23-41).
  def test_user_notifications_items_exist_only_with_preview_macos_un
    # FERRO_OPTIONS names the option set the repository's build compiled.
    expected = {
      nil => %w[z],
      "preview-macos-un" => %w[z preview-macos-un],
      "d" => %w[z d],
      "d_vendored" => %w[z d_vendored],
      "d-only" => %w[d],
      "d_vendored-only" => %w[d_vendored],
    }.fetch(ENV.fetch("FERRO_OPTIONS", "")[/(?<=notify_rust:)[^,]+/])

    assert_equal expected, NotifyRust::FEATURES
    assert_predicate NotifyRust::FEATURES, :frozen?
    %i[InterruptionLevel AuthorizationStatus NotificationSettingStatus NotificationSettings].each do |name|
      assert_equal UN, NotifyRust.const_defined?(name, false), name
    end
    %i[
      check_bundle
      request_auth
      request_auth_blocking
      get_notification_settings
      get_notification_settings_blocking
].each do |name|
      assert_equal UN, NotifyRust.respond_to?(name), name
    end
    assert_equal UN, NotifyRust::Notification.method_defined?(:interruption_level)
    assert_equal UN, NotifyRust::NotificationHandle.method_defined?(:update_async)
    assert_equal UN, NotifyRust::Error.const_defined?(:MacUserNotifications, false)
  end

  # notify-rust hides at_bus (src/notification.rs:141-142), so it is
  # outside the crate's public API and not bound anywhere
  # (docs/contributors/design/translation.md, the hidden-item row).
  # Deprecated items are bound: the actions setter everywhere, show_debug
  # on Linux (src/notification.rs:461-475, :588-601).
  def test_hidden_items_are_not_bound_and_deprecated_ones_are
    refute_respond_to NotifyRust::Notification, :at_bus
    assert_equal(-1, NotifyRust::Builder.instance_method(:actions).arity)
    assert_equal PLATFORM == :linux, NotifyRust::Notification.method_defined?(:show_debug)
  end

  # Only macOS's handle has a public new (src/macos/nsusernotifications.rs:14-20);
  # elsewhere only show makes one.
  def test_a_handle_is_made_by_new_only_on_macos
    assert_equal PLATFORM == :macos, NotifyRust::NotificationHandle.respond_to?(:new)
  end

  def test_windows_items_exist_only_on_windows
    assert_equal PLATFORM == :windows, NotifyRust::Notification.method_defined?(:app_id)
  end

  def test_urgency_exists_where_notify_rust_has_it
    assert_equal PLATFORM != :macos || UN, NotifyRust::Notification.method_defined?(:urgency)
    assert_equal PLATFORM != :macos || UN, NotifyRust::NotificationHandle.method_defined?(:summary),
      "a handle answers the setters where notify-rust's derefs to the notification"
  end

  def test_every_platform_has_the_common_api
    %i[
      appname
      summary
      subtitle
      body
      icon
      auto_icon
      image_path
      sound_name
      timeout
      actions
      action
      id
      finalize
      show
].each { |name| assert NotifyRust::Notification.method_defined?(name), name }
    %i[wait_for_action wait_for_response on_close debug].each do |name|
      assert NotifyRust::NotificationHandle.method_defined?(name), name
    end
    assert_includes %i[linux macos windows], PLATFORM
  end
end
