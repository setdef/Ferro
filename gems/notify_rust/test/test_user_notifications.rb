# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
# SPDX-SnippetComment: mac-usernotifications 0.3.1's error messages
#   (src/error.rs:1-20) and Debug texts, which these tests pin
#++

# What a build with notify-rust's preview-macos-un has that needs no
# notification center: the values, the errors, the builder's new setters,
# and every entry point's refusal outside an application bundle, which
# this test process is not. test/desktop/test_user_notifications.rb sends
# notifications from inside one.
class TestUserNotifications < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def setup
    skip_unless_platform(:macos)
    skip "needs a build with preview-macos-un" unless NotifyRust::FEATURES.include?("preview-macos-un")
  end

  # The helper that makes a handle in the class it is given is reachable
  # through const_get, so it refuses a class that is not the handle's own
  # or a subclass of it, before it sends anything.
  def test_the_native_handle_constructor_refuses_a_class_that_is_not_a_handle_class
    native = NotifyRust.const_get(:Native)
    notification = NotifyRust::Notification.new

    [Integer, String, Object, NotifyRust::Notification].each do |klass|
      assert_raises(TypeError, klass.to_s) { native.notification_handle_new(klass, notification) }
    end
  end

  def test_each_enum_is_its_frozen_variants_with_rusts_debug_text
    {
      NotifyRust::InterruptionLevel => %w[Passive Active TimeSensitive Critical],
      NotifyRust::AuthorizationStatus => %w[NotDetermined Denied Authorized Provisional Ephemeral Unknown],
      NotifyRust::NotificationSettingStatus => %w[NotSupported Disabled Enabled Unknown],
    }.each do |enum, names|
      names.each do |name|
        value = enum.const_get(name)

        assert_equal name, value.debug
        assert_predicate value, :frozen?
        assert_same value, value.dup
        assert_same value, value.clone
        assert_raises(ArgumentError) { value.clone(freeze: false) }
        assert_equal value, Marshal.load(Marshal.dump(value))
        assert_equal value.hash, value.clone.hash
      end
      assert_raises(NoMethodError) { enum.new(:Other) }
    end
    refute_equal NotifyRust::InterruptionLevel::Critical, NotifyRust::Urgency::Critical
  end

  def test_settings_are_a_value_with_six_fields_and_rusts_debug_text
    status = NotifyRust::NotificationSettingStatus
    settings = NotifyRust::NotificationSettings.new(NotifyRust::AuthorizationStatus::Denied, status::Enabled,
      status::NotSupported, status::Enabled, status::Disabled, status::Unknown)

    assert_equal "NotificationSettings { authorization_status: Denied, alert_enabled: Enabled, " \
      "badge_enabled: NotSupported, sound_enabled: Enabled, lock_screen_enabled: Disabled, " \
      "notification_center_enabled: Unknown }", settings.debug
    assert_equal status::Disabled, settings.lock_screen_enabled
    assert_equal settings, settings.with(alert_enabled: status::Enabled)
    assert_raises(TypeError) { settings.with(badge_enabled: :Enabled).debug }
  end

  # mac-usernotifications derives PartialEq and Eq for NotificationSettings
  # and no Hash (src/settings.rs:70), so == compares by value, as Data's
  # does, and eql? and hash stay Ruby's identity.
  def test_settings_compare_by_value_and_keep_rubys_eql_and_hash
    status = NotifyRust::NotificationSettingStatus
    fields = [
      NotifyRust::AuthorizationStatus::Denied,
      status::Enabled,
      status::NotSupported,
      status::Enabled,
      status::Disabled,
      status::Unknown,
]
    first = NotifyRust::NotificationSettings.new(*fields)
    second = NotifyRust::NotificationSettings.new(*fields)

    assert_equal first, second
    refute first.eql?(second)
    refute_equal first.hash, second.hash
    assert first.eql?(first)
    refute_equal first, first.with(alert_enabled: status::Disabled)
  end

  # The native layer answers the six names in the order of the crate's
  # fields (mac-usernotifications src/settings.rs:70-84); each lands in its
  # own field.
  def test_a_settings_tag_fills_each_field_in_the_crates_order
    status = NotifyRust::NotificationSettingStatus
    settings = NotifyRust::NotificationSettings.__send__(:from_native, %i[Provisional Enabled NotSupported Disabled Unknown Enabled])

    assert_equal NotifyRust::AuthorizationStatus::Provisional, settings.authorization_status
    assert_equal status::Enabled, settings.alert_enabled
    assert_equal status::NotSupported, settings.badge_enabled
    assert_equal status::Disabled, settings.sound_enabled
    assert_equal status::Unknown, settings.lock_screen_enabled
    assert_equal status::Enabled, settings.notification_center_enabled
  end

  def test_each_error_has_mac_usernotifications_message_and_debug_text
    {
      NoBundleIdentifier: ["No bundle identifier found. UNUserNotificationCenter requires a valid .app bundle.", "NoBundleIdentifier"],
      NotificationRejected: ["macOS rejected the notification request", "NotificationRejected"],
      ResponseDeliveryInterupted: ["Response delivery was interrupted", "ResponseDeliveryInterupted(Canceled)"],
      MainThreadNotRunning: ["Mainthread not running", "MainThreadNotRunning"],
    }.each do |name, (message, debug)|
      error = NotifyRust::MacOsError.const_get(name).new

      assert_kind_of NotifyRust::MacOsError, error
      assert_equal message, error.message
      assert_equal debug, error.debug
      assert_equal "elsewhere", NotifyRust::MacOsError.const_get(name).new("elsewhere").message
    end
    assert_nil NotifyRust::MacOsError.new("a later variant").debug
    assert_operator NotifyRust::Error::MacUserNotifications, :<, NotifyRust::Error
  end

  # An instance of a subclass of a variant, named or anonymous, has the
  # variant's message and Debug text, as the variant's own instance does.
  def test_a_subclass_of_a_variant_has_the_variants_message_and_debug_text
    variant = NotifyRust::MacOsError::ResponseDeliveryInterupted
    [Class.new(variant), Class.new(variant) { def self.name = "NamedSubclass" }].each do |subclass|
      error = subclass.new

      assert_equal variant.new.message, error.message
      assert_equal variant.new.debug, error.debug
    end
  end

  # A subclass of the base error extends no variant, so it reads as the base
  # error does, even when its name is a variant's (#288).
  def test_a_subclass_of_the_base_error_has_the_base_errors_debug_text
    [Class.new(NotifyRust::MacOsError), Class.new(NotifyRust::MacOsError) { def self.name = "NoBundleIdentifier" }].each do |subclass|
      assert_nil subclass.new("elsewhere").debug
    end
  end

  # mac-usernotifications' Error derives PartialEq and Eq, not Hash
  # (mac-usernotifications 0.3.1 src/error.rs:2), so == compares by class
  # and fields, and eql? and hash stay Ruby's.
  def test_each_error_compares_as_the_crates_derive_does
    error = NotifyRust::MacOsError
    one = error::NoBundleIdentifier.new

    assert_equal one, error::NoBundleIdentifier.new("elsewhere")
    assert_equal one, assert_raises(error::NoBundleIdentifier) { NotifyRust.check_bundle }
    refute_equal one, error::NotificationRejected.new
    refute_equal one, error.new
    refute_equal one, StandardError.new(one.message)
    assert_equal error.new, error.new
    refute_operator one, :eql?, error::NoBundleIdentifier.new
    refute_equal one.hash, error::NoBundleIdentifier.new.hash
  end

  # notify-rust's schedule_raw gives Duration::from_secs_f64 the seconds to
  # wait, which panics for one it cannot hold (src/macos/
  # unusernotifications.rs:302-304); the gem refuses it first, before it
  # asks for a bundle.
  def test_schedule_raw_refuses_a_timestamp_the_crate_would_panic_on
    notification = NotifyRust::Notification.new.summary("much later")

    [Float::INFINITY, 1e300, 1e19 * 2].each do |timestamp|
      error = assert_raises(ArgumentError, timestamp.to_s) { notification.schedule_raw(timestamp) }

      assert_equal "cannot convert float seconds to Duration: value is either too big or NaN", error.message
    end
    [Float::NAN, -Float::INFINITY, 0.0].each do |timestamp|
      assert_raises(NotifyRust::Error::MacUserNotifications, timestamp.to_s) { notification.schedule_raw(timestamp) }
    end
  end

  def test_the_builder_sets_the_interruption_level_urgency_and_a_string_id
    level = NotifyRust::InterruptionLevel

    assert_includes NotifyRust::Notification.new.interruption_level(level::Passive).debug, "interruption_level: Some(Passive)"
    {
      urgency::Low => "Passive",
      urgency::Normal => "Active",
      urgency::Critical => "TimeSensitive",
      level::Critical => "Critical",
    }.each do |given, set|
      assert_includes NotifyRust::Notification.new.urgency(given).debug, "interruption_level: Some(#{set})"
    end
    assert_includes NotifyRust::Notification.new.id("status").debug, 'id: Some(Mac("status"))'
    assert_includes NotifyRust::Notification.new.id(7).debug, "id: Some(Xdg(7))"
    assert_includes NotifyRust::Notification.new.id(NotifyRust::NotificationId::Mac.new("x")).debug, 'id: Some(Mac("x"))'
    assert_raises(TypeError) { NotifyRust::Notification.new.interruption_level(:Passive) }
    assert_raises(TypeError) { NotifyRust::Notification.new.urgency(:Critical) }
    assert_raises(RangeError) { NotifyRust::Notification.new.id(-1) }
  end

  def test_from_maps_each_urgency_as_the_crate_does
    level = NotifyRust::InterruptionLevel
    urgency = NotifyRust::Urgency

    assert_same level::Passive, level.from(urgency::Low)
    assert_same level::Active, level.from(urgency::Normal)
    assert_same level::TimeSensitive, level.from(urgency::Critical)
    assert_raises(TypeError) { level.from(level::Critical) }
    assert_raises(TypeError) { level.from(:Low) }
  end

  # notify-rust deprecates Urgency's export only without the feature
  # (src/lib.rs:229-233), so naming it here warns nothing.
  def test_urgency_is_not_deprecated_with_the_feature
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    _, warned = capture_io { NotifyRust::Urgency }

    assert_empty warned
  ensure
    Warning[:deprecated] = deprecated
  end

  # Outside a bundle every entry point says so, with notify-rust's
  # errors; the async ones as their Future's value.
  def test_outside_a_bundle_every_entry_point_raises_no_bundle_identifier
    [
      -> { NotifyRust.check_bundle },
      -> { NotifyRust.request_auth_blocking },
      -> { NotifyRust.request_auth.value },
      -> { NotifyRust.get_notification_settings_blocking },
      -> { NotifyRust.get_notification_settings.value },
    ].each do |call|
      error = assert_raises(NotifyRust::MacOsError::NoBundleIdentifier, &call)

      assert_equal "NoBundleIdentifier", error.debug
    end
  end

  # set_application swaps the bundle identifier macOS reports, so notify-rust's
  # check passes outside a bundle and the center would then abort the process;
  # the gem refuses each such call instead
  # (docs/contributors/design/gems/notify_rust.md, "The bundle swap with
  # preview-macos-un"). The child runs Ruby's own way, outside any bundle.
  def test_after_set_application_outside_a_bundle_the_center_is_not_reached
    outcome, warned = in_child(<<~RUBY)
      Warning[:deprecated] = true
      n = Ferro::NotifyRust
      set = n.set_application("com.apple.Finder")
      checked = n.check_bundle
      refused = [-> { n.request_auth_blocking }, -> { n.get_notification_settings.value }].map do |call|
        call.call
      rescue n::MacOsError => e
        e.class.name
      end
      again = begin
        n.set_application("com.apple.Finder")
      rescue n::Error::MacNotificationSys => e
        [e.message, e.debug]
      end
      [set, checked, refused, again]
    RUBY

    assert_equal [
      nil,
      nil,
      ["Ferro::NotifyRust::MacOsError::NoBundleIdentifier"] * 2,
      ["Application 'com.apple.Finder' can only be set once.", 'Application(AlreadySet("com.apple.Finder"))'],
], outcome
    assert_includes warned, "these functions have no effect in this configuration"
  end

  private def urgency
    NotifyRust::Urgency
  end
end

#--
# SPDX-SnippetEnd
#++
