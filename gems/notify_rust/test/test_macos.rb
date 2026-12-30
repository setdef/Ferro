# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# macOS's default build has these items and no other build does, so the file
# runs there and nowhere else.
return unless NotifySuite::NS

# macOS, through mac-notification-sys, but for showing a notification,
# which desktop/test_macos.rb does. Its application hook is set once per
# process, so the tests that touch it run in a child.
class TestMacOS < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def test_the_first_set_application_wins
    outcome, = in_child(<<~RUBY)
      first = Ferro::NotifyRust.set_application("com.apple.finder")
      second = begin
        Ferro::NotifyRust.set_application("com.apple.finder")
      rescue Ferro::NotifyRust::MacOsError::Application => e
        [e.class.name, e.message, e.to_a.first.class.name, e.to_a.first.to_a, e.debug]
      end
      [first, second]
    RUBY

    assert_nil outcome.first
    # set_application returns mac-notification-sys's own error, whose tree
    # is apart from notify-rust's, and Rust formats its Debug text.
    assert_equal [
      "Ferro::NotifyRust::MacOsError::Application",
      "Application 'com.apple.finder' can only be set once.",
      "Ferro::NotifyRust::ApplicationError::AlreadySet",
      ["com.apple.finder"],
      'Application(AlreadySet("com.apple.finder"))',
], outcome.last
  end

  def test_an_unknown_bundle_cannot_be_set
    outcome, = in_child(<<~RUBY)
      begin
        Ferro::NotifyRust.set_application("no.such.bundle.ferro")
      rescue Ferro::NotifyRust::MacOsError => e
        e => Ferro::NotifyRust::MacOsError::Application[Ferro::NotifyRust::ApplicationError::CouldNotSet[name]]
        [e.class.name, e.message, name]
      end
    RUBY

    assert_equal [
      "Ferro::NotifyRust::MacOsError::Application",
      %(Could not set application 'no.such.bundle.ferro', using default "com.apple.Terminal"),
      "no.such.bundle.ferro",
],
      outcome
  end

  def test_get_bundle_identifier_or_default_asks_applescript
    assert_equal "com.apple.finder", NotifyRust.get_bundle_identifier_or_default("Finder")
    assert_equal "com.apple.Finder", NotifyRust.get_bundle_identifier_or_default("No Such App Ferro")
  end

  def test_scheduling_in_the_past_raises_mac_notification_sys_error
    notification = NotifyRust::Notification.new.summary("too late")
    error = assert_raises(NotifyRust::Error::MacNotificationSys) do
      notification.schedule_raw(0.0)
    end

    assert_equal "Can not schedule notification in the past", error.message
    assert_raises(NotifyRust::Error::MacNotificationSys) { notification.schedule(Time.now - 60) }
    assert_raises(TypeError) { notification.schedule(0) }
  end

  # reply and NsNotificationExt's setters run notify-rust's own, which
  # store what notify-rust reads when it sends (src/notification.rs:239-254,
  # src/macos/ns_ext.rs:33-43): private fields, which Debug shows.
  def test_reply_and_the_ns_labels_reach_notify_rusts_fields
    notification = NotifyRust::Notification.new.summary("Lunch?")

    assert_same notification, notification.reply("Where to?")
    assert_same notification, notification.close_button("Neither")
    assert_same notification, notification.actions_label("Pills")
    debug = notification.debug

    assert_includes debug, 'reply_placeholder: Some("Where to?")'
    assert_includes debug, 'close_button: Some("Neither")'
    assert_includes debug, 'actions_label: Some("Pills")'
    assert_includes NotifyRust::Notification.new.debug, "reply_placeholder: None"
    assert_includes NotifyRust::Notification.ancestors, NotifyRust::NsNotificationExt
    assert_includes notification.finalize.debug, 'close_button: Some("Neither")', "finalize copies them"
    assert_raises(TypeError) { notification.reply(nil) }
    assert_raises(TypeError) { notification.close_button(:x) }
    assert_raises(FrozenError) { notification.dup.freeze.reply("x") }
    assert_raises(FrozenError) { notification.dup.freeze.actions_label("x") }
  end

  def test_macos_has_no_hints_or_urgency_and_urgency_is_deprecated
    notification = NotifyRust::Notification.new

    refute_respond_to notification, :hint
    refute_respond_to notification, :urgency
    refute_respond_to notification, :app_id
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    # Ruby warns the first time a line names the constant, and this test runs
    # twice in a process (test_sharing_calls.rb).
    _, warnings = capture_io { NotifyRust.const_get(:Urgency) }

    assert_includes warnings, "constant Ferro::NotifyRust::Urgency is deprecated"
  ensure
    Warning[:deprecated] = deprecated
  end

  # An error's Rust Debug text names its variant by walking from its class
  # to the gem's own, so an instance of a subclass, named or anonymous,
  # reads as the variant it extends.
  def test_a_subclass_of_a_mac_os_error_has_its_variants_debug_text
    already_set = NotifyRust::ApplicationError::AlreadySet
    delivery = NotifyRust::NotificationError::UnableToDeliver

    subclasses(NotifyRust::MacOsError::Application) do |outer|
      subclasses(already_set) do |inner|
        assert_equal 'Application(AlreadySet("x"))', outer.new(inner.new("x")).debug
      end
    end
    subclasses(NotifyRust::MacOsError::Notification) do |outer|
      subclasses(delivery) do |inner|
        assert_equal "Notification(UnableToDeliver)", outer.new(inner.new).debug
      end
    end
    subclasses(already_set) { |inner| assert_equal 'AlreadySet("x")', inner.new("x").debug }
    subclasses(delivery) { |inner| assert_equal "UnableToDeliver", inner.new.debug }
  end

  # A subclass of the base error itself extends no variant, so it reads as
  # the base error does, and the walk stops at the base error for an
  # instance that holds no inner error (#288).
  def test_a_subclass_of_a_base_error_has_the_base_errors_debug_text
    subclasses(NotifyRust::MacOsError) { |outer| assert_nil outer.new("other").debug }
    subclasses(NotifyRust::ApplicationError) { |inner| assert_nil inner.new("x").debug }
    assert_nil NotifyRust::MacOsError.new("other").debug
  end

  # The helper that makes a handle in the class it is given is reachable
  # through const_get, so it refuses a class that is not the handle's own
  # or a subclass of it: a native object of Integer or String would crash
  # the VM. Building a handle sends nothing in this backend.
  def test_the_native_handle_constructor_refuses_a_class_that_is_not_a_handle_class
    native = NotifyRust.const_get(:Native)
    notification = NotifyRust::Notification.new

    [Integer, String, Object, NotifyRust::Notification].each do |klass|
      assert_raises(TypeError, klass.to_s) { native.notification_handle_new(klass, notification) }
    end
    subclass = Class.new(NotifyRust::NotificationHandle)

    assert_instance_of subclass, native.notification_handle_new(subclass, notification)
  end

  private def subclasses(parent)
    yield Class.new(parent)
    yield Class.new(parent) { def self.name = "NamedSubclass" }
  end
end
