# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Notifications through UNUserNotificationCenter, notify-rust's
# preview-macos-un backend, from inside an application bundle.
#
# The center serves only a process that is part of a signed application bundle,
# launched through Launch Services (docs/contributors/design/gems/notify_rust.md,
# "macOS with preview-macos-un"). NotifySuite::AppBundle builds one around this
# Ruby and runs a script in it; the script reports what it saw through a file.
# Each notification has a two-second timeout, after which notify-rust removes it
# and reports it as timed out, so no test needs a person to answer, whether or
# not the user has allowed the bundle's notifications.
class TestUserNotificationsInABundle < Minitest::Test
  include NotifySuite

  # The title every test notification carries.
  TITLE = "ferro-notify_rust test"

  def setup
    skip_unless_platform(:macos)
    skip "needs a build with preview-macos-un" unless Ferro::NotifyRust::FEATURES.include?("preview-macos-un")
  end

  # Runs +body+, a script that shows notifications, inside a bundle, and returns
  # its value. A center that rejects every notification from the bundle, as one
  # that has not registered the application does, makes the body unreachable:
  # GitHub's macOS runner answers request_auth false at once and rejects show,
  # as the center does for a bundle that Launch Services did not start
  # (docs/contributors/design/gems/notify_rust.md, "macOS with
  # preview-macos-un"). The script then reports the rejection and the settings
  # it read first, which the test checks before it skips the rest, saying why.
  private def shown(body)
    outcome = AppBundle.run(<<~RUBY)
      n = Ferro::NotifyRust
      status = n.get_notification_settings_blocking.authorization_status.debug
      rejected = begin
        n::Notification.new.summary(#{TITLE.dump}).show.close
        nil
      rescue n::Error::MacUserNotifications => e
        [status, e.message, e.debug]
      end
      rejected ? ["rejected", *rejected] : ["shown", -> { #{body} }.call]
    RUBY
    kind, *rest = outcome
    return rest.first if kind == "shown"

    status, message, debug = rest
    refute_equal "Authorized", status, "the center rejected an application it authorized: #{message}"
    assert_equal ["macOS rejected the notification request", "Error { kind: MacUserNotifications(NotificationRejected) }"],
      [message, debug]
    skip "this session's notification center rejects the bundle's notifications (#{status}), so nothing it shows can be waited on"
  end

  # The bundle passes the check, and what the center says about the
  # application agrees with itself: request_auth answers true exactly
  # when the settings say Authorized, before and after asking.
  def test_inside_a_bundle_the_center_answers_the_bundle_check_settings_and_auth
    outcome = AppBundle.run(<<~RUBY)
      n = Ferro::NotifyRust
      checked = n.check_bundle
      before = n.get_notification_settings_blocking
      granted = n.request_auth_blocking
      after = n.get_notification_settings_blocking
      later = n.get_notification_settings.value
      again = n.request_auth.value
      [checked, before.debug, granted, after.debug, after.authorization_status.debug, later == after, again]
    RUBY

    checked, before, granted, after, status, same, again = outcome

    assert_nil checked
    assert_match(/\ANotificationSettings \{ authorization_status: \w+, alert_enabled: \w+, /, before)
    assert_includes [true, false], granted
    assert_equal granted, status == "Authorized", after
    assert same, "the async settings agree with the blocking ones"
    assert_equal granted, again
  end

  # show sends at once and returns a live handle, which dereferences to
  # its notification and answers its identifier. A two-second timeout
  # ends each wait: notify-rust reports a timed-out notification as the
  # action "" (src/macos/unusernotifications.rs:181-193), its close as
  # Expired, and its response as Action("").
  def test_show_sends_and_each_wait_ends_with_the_timeout
    outcome = shown(<<~RUBY)
      n = Ferro::NotifyRust
      two = n::Timeout::Milliseconds.new(2000)
      handle = n::Notification.new.summary(#{TITLE.dump}).timeout(two).show
      seen = { "id" => handle.id.class.name, "uuid" => handle.id.to_a.first, "summary" => handle.summary, "debug" => handle.debug }
      actions = []
      handle.wait_for_action { |action| actions << action }
      seen["action"] = actions
      seen["spent"] = begin
        handle.id
      rescue IOError => e
        e.message
      end
      reasons = []
      n::Notification.new.summary(#{TITLE.dump}).timeout(two).show { |shown| shown.on_close { |reason| reasons << reason } }
      seen["reasons"] = reasons.map(&:debug)
      responses = []
      n::Notification.new.summary(#{TITLE.dump}).timeout(two).show { |shown| shown.wait_for_response { |response| responses << response } }
      seen["responses"] = responses.map(&:debug)
      seen
    RUBY

    assert_equal "Ferro::NotifyRust::NotificationId::Mac", outcome["id"]
    assert_match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/, outcome["uuid"])
    assert_equal TITLE, outcome["summary"]
    assert_match(/\ANotificationHandle \{ notification: Notification \{ /, outcome["debug"])
    assert_equal [""], outcome["action"]
    assert_equal "Ferro::NotifyRust::NotificationHandle consumed by NotificationHandle#wait_for_action", outcome["spent"]
    assert_equal ["Expired"], outcome["reasons"]
    assert_equal ['Action("")'], outcome["responses"]
  end

  # The handle's own calls: update resends under the same identifier, the
  # async forms finish as Futures, close returns at once, and an
  # identifier set ahead of time is the one the handle answers.
  def test_the_handle_updates_closes_and_keeps_its_identifier
    outcome = shown(<<~RUBY)
      n = Ferro::NotifyRust
      handle = n::Notification.new.summary(#{TITLE.dump}).id("ferro-notify_rust-test").show
      id = handle.id
      handle.summary(#{"#{TITLE} 2".dump})
      updated = handle.update
      future = handle.update_async
      asynced = future.value
      closed_async = handle.close_async.value
      closed = handle.close
      shown = n::Notification.new.summary(#{TITLE.dump}).show_async.value
      made = n::NotificationHandle.new(n::Notification.new.summary(#{TITLE.dump}))
      inside = n::NotificationHandle.new(n::Notification.new.summary(#{TITLE.dump})) { |each| each.id.class.name }
      [id.class.name, id.to_a, handle.id.to_a, updated, asynced, closed_async, closed, shown.class.name, made.id.class.name, inside, handle.debug]
    RUBY

    id_class, id, again, updated, asynced, closed_async, closed, shown, made, inside, debug = outcome

    assert_equal "Ferro::NotifyRust::NotificationId::Mac", id_class
    assert_equal ["ferro-notify_rust-test"], id
    assert_equal id, again
    assert_nil updated
    assert_nil asynced
    assert_nil closed_async
    assert_nil closed
    assert_equal "Ferro::NotifyRust::NotificationHandle", shown
    assert_equal "Ferro::NotifyRust::NotificationId::Mac", made
    assert_equal "Ferro::NotifyRust::NotificationId::Mac", inside
    assert_includes debug, %(summary: "#{TITLE} 2")
  end

  # NotificationHandle.new makes a handle in the class it is called on, as
  # Class#new does (docs/contributors/design/translation.md, "A class method
  # that makes a value"), with and without a block.
  def test_notification_handle_new_on_a_subclass_answers_an_instance_of_it
    outcome = shown(<<~RUBY)
      named = Class.new(Ferro::NotifyRust::NotificationHandle)
      notification = Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump})
      [named.new(notification).instance_of?(named), named.new(notification) { |handle| handle.instance_of?(named) }]
    RUBY

    assert_equal [true, true], outcome
  end

  # update resends the notification under the handle's identifier
  # (src/macos/unusernotifications.rs:79-96), which it also records in the
  # notification the handle holds.
  def test_update_records_the_identifier_in_the_notification_it_resends
    outcome = shown(<<~RUBY)
      n = Ferro::NotifyRust
      blocking = n::Notification.new.summary(#{TITLE.dump}).show
      asynced = n::Notification.new.summary(#{TITLE.dump}).show
      before = [blocking.debug, asynced.debug]
      blocking.update
      asynced.update_async.value
      [blocking.id.to_a.first, asynced.id.to_a.first, before, [blocking.debug, asynced.debug]]
    RUBY

    blocking_id, asynced_id, before, after = outcome

    assert(before.all? { |text| text.include?("id: None") }, before.inspect)
    assert_includes after[0], %(id: Some(Mac("#{blocking_id}")))
    assert_includes after[1], %(id: Some(Mac("#{asynced_id}")))
  end

  # A wait or show away from the main thread finishes only while the main
  # thread runs its run loop (mac-usernotifications src/lib.rs:211-225).
  # Here the main thread waits on a Ruby thread instead, so show raises
  # MainThreadNotRunning, as notify-rust returns it.
  def test_show_away_from_the_main_thread_needs_the_main_run_loop
    outcome = AppBundle.run(<<~RUBY)
      n = Ferro::NotifyRust
      Thread.new do
        n::Notification.new.summary(#{TITLE.dump}).show
        :shown
      rescue n::Error::MacUserNotifications => e
        [e.message, e.debug]
      end.value
    RUBY

    assert_equal ["Mainthread not running", "Error { kind: MacUserNotifications(MainThreadNotRunning) }"], outcome
  end
end
