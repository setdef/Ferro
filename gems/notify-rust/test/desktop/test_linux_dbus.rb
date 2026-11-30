# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Notifications through dbus-rs, in a build with notify-rust's d or d_vendored
# feature, which notify-rust uses while DBUSRS is set (src/xdg/mod.rs:410-475).
# The handle lives on a thread of its own there, since dbus-rs makes it neither
# Send nor Sync (doc/contributors/design/gems/notify-rust.md, "The Linux handle
# with dbus-rs"); these tests drive it against dunst, as test_linux.rb drives
# the zbus one, which runs the same way in such a build.
class TestLinuxDbusNotifications < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  def setup
    skip_unless_platform(:linux)
    skip "needs a build with d or d_vendored" unless NotifyRust::FEATURES.intersect?(%w[d d_vendored])
    require_server
    Server.run("dunstctl", "close-all")
    ENV["DBUSRS"] = "1"
  end

  def teardown
    ENV.delete("DBUSRS")
  end

  private def notification(summary = name)
    NotifyRust::Notification.new.summary(summary)
  end

  private def displayed
    Integer(Server.run("dunstctl", "count", "displayed").strip)
  end

  # As test_linux.rb's helper: runs +action+ once a wait listens.
  private def once_listening(&action)
    before = Server.match_rules("NotificationClosed")
    Thread.new do
      Thread.current.report_on_exception = false
      200.times { Server.listening_since?("NotificationClosed", before) ? break : sleep(0.05) }
      raise "no wait started listening" unless Server.listening_since?("NotificationClosed", before)

      action.call
    end
  end

  def test_show_goes_through_dbus_rs_while_dbusrs_is_set
    assert_equal NotifyRust::DbusStack::Dbus, NotifyRust.dbus_stack
    handle = notification("through dbus-rs").show

    assert_operator handle.id, :>, 0
    assert_equal 1, displayed
    assert_match(/\ANotificationHandle \{ inner: Dbus\(DbusNotificationHandle \{ id: #{handle.id}, /, handle.debug)
    assert_equal "through dbus-rs", handle.summary
    ENV.delete("DBUSRS")

    assert_equal NotifyRust::DbusStack::Zbus, NotifyRust.dbus_stack
    assert_match(/\ANotificationHandle \{ inner: Zbus\(/, notification("through zbus").show.debug)
  end

  def test_a_wait_passes_the_action_and_uses_the_handle_up
    handle = notification("click me").action("default", "default").timeout(NotifyRust::Timeout::Never).show
    clicker = once_listening { Server.run("dunstctl", "action", "0") }
    actions = []
    handle.wait_for_action { |action| actions << action }
    clicker.join

    assert_equal ["default"], actions
    error = assert_raises(IOError) { handle.id }
    assert_equal "Ferro::NotifyRust::NotificationHandle consumed by NotificationHandle#wait_for_action", error.message
  end

  def test_on_close_and_wait_for_response_report_a_close
    reasons = []
    handle = notification("close me").show
    closer = once_listening { Server.run("dunstctl", "close") }
    handle.on_close { |reason| reasons << reason.debug }
    closer.join
    responses = []
    handle = notification("close me too").show
    closer = once_listening { Server.run("dunstctl", "close") }
    handle.wait_for_response { |response| responses << response.debug }
    closer.join

    assert_equal ["Dismissed"], reasons
    assert_equal ["Closed(Dismissed)"], responses
  end

  # A setter changes the notification the handle holds, which update sends
  # again (src/xdg/dbus_rs/handle.rs:55-58), and close takes the handle.
  def test_update_sends_the_change_and_close_takes_the_handle
    handle = notification("Latest News").show
    id = handle.id
    handle.summary("Latest News (Correction)")
    handle.update

    assert_equal id, handle.id
    assert_includes handle.debug, 'summary: "Latest News (Correction)"'
    assert_equal 1, displayed
    handle.close

    assert_raises(IOError) { handle.id }
    50.times { displayed.zero? ? break : sleep(0.1) }
    assert_equal 0, displayed
  end

  # notify-rust's async methods panic on a dbus-rs handle
  # (src/xdg/mod.rs:182-195, :228-238); the gem refuses them first, with
  # the panic's text, and the handle stays usable, since neither takes it.
  def test_the_async_methods_are_refused_on_a_dbus_rs_handle
    handle = notification("no async").show

    [-> { handle.close_async.value }, -> { handle.wait_for_action_async { |response| response }.value }].each do |call|
      error = assert_raises(NotImplementedError, &call)

      assert_equal "not implemented: async methods are not supported with the `dbus` backend", error.message
    end
    assert_operator handle.id, :>, 0
  end

  # The threads this process runs for notify-rust's handles. Linux names
  # a thread's comm in 15 characters. A thread that ends between the
  # listing and the read has no comm file left, and is no longer running.
  private def handle_threads
    Dir.glob("/proc/self/task/*/comm").count do |path|
      File.read(path).start_with?("ferro-notify-ru")
    rescue Errno::ENOENT, Errno::ESRCH
      false
    end
  end

  # The count once collecting handles from earlier tests has stopped
  # changing it.
  private def settled_handle_threads
    seen = nil
    100.times do
      GC.start
      sleep 0.05
      now = handle_threads
      break if now == seen

      seen = now
    end
    seen
  end

  private def show_and_forget(count)
    Array.new(count) { |each| notification("forgotten #{each}").show }.size
  end

  # A handle's thread keeps the handle until the Ruby object goes, then
  # ends, so a program that shows many notifications does not accumulate
  # threads. Both stacks run on that thread, so DBUSRS is not set here.
  def test_a_thread_ends_when_its_handle_is_collected
    ENV.delete("DBUSRS")
    before = settled_handle_threads
    kept = Array.new(3) { |each| notification("kept #{each}").show }

    assert_equal before + 3, handle_threads
    show_and_forget(5)
    100.times do
      GC.start
      (handle_threads == before + 3) ? break : sleep(0.05)
    end

    assert_equal before + 3, handle_threads
    assert_equal 3, kept.size
  end

  # With no bus to reach, dbus-rs's error raises Error::Dbus.
  def test_without_a_bus_show_raises_error_dbus
    outcome, = in_child(<<~RUBY, "DBUSRS" => "1", "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/ferro-bus")
      begin
        Ferro::NotifyRust::Notification.new.summary("nowhere").show
        nil
      rescue Ferro::NotifyRust::Error => e
        [e.class.name, e.debug.to_s.start_with?("Error { kind: Dbus(")]
      end
    RUBY

    assert_equal ["Ferro::NotifyRust::Error::Dbus", true], outcome
  end
end
