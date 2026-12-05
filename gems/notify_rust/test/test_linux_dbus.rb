# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Notifications through dbus-rs, in a build with notify-rust's d or d_vendored
# feature, which notify-rust uses while DBUSRS is set, and always in a build
# without its default z (src/xdg/mod.rs:410-475).
# The handle lives on a thread of its own there, since dbus-rs makes it neither
# Send nor Sync (gems/notify_rust/docs/contributors/design.md, "The Linux handle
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

  def test_a_handles_readers_answer_frozen_copies
    handle = notification("kept").action("default", "Open").show

    assert_predicate handle.summary, :frozen?
    assert_raises(FrozenError) { handle.actions << "x" }
    assert_raises(FrozenError) { handle.hints << NotifyRust::Hint::Transient.new(true) }
  end

  def test_show_goes_through_dbus_rs_while_dbusrs_is_set
    assert_equal NotifyRust::DbusStack::Dbus, NotifyRust.dbus_stack
    handle = notification("through dbus-rs").show

    assert_operator handle.id, :>, 0
    assert_equal 1, displayed
    assert_match(/\ANotificationHandle \{ inner: Dbus\(DbusNotificationHandle \{ id: #{handle.id}, /, handle.debug)
    assert_equal "through dbus-rs", handle.summary
  end

  # With zbus built, notify-rust sends through it once DBUSRS is unset
  # (src/xdg/mod.rs:443-451). Without it, dbus-rs is the only stack, and
  # notify-rust reads no variable (src/xdg/mod.rs:437-440, :462-465).
  def test_without_dbusrs_show_goes_through_zbus_if_built_and_otherwise_dbus_rs
    ENV.delete("DBUSRS")
    stack = NotifyRust::FEATURES.include?("z") ? "Zbus" : "Dbus"

    assert_same NotifyRust::DbusStack.const_get(stack), NotifyRust.dbus_stack
    assert_match(/\ANotificationHandle \{ inner: #{stack}\(/, notification("without DBUSRS").show.debug)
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
    skip "a build without z has no async methods to refuse" unless NotifyRust::FEATURES.include?("z")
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
      File.read(path).start_with?("ferro-notify_ru")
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

  # Whether the count reaches +count+, collecting as it waits. A thread that
  # a handle's thread started takes that thread's name until it names itself,
  # so one reading can count a thread no handle owns. The count the handles'
  # threads settle at, which a thread kept for good would hold above +count+,
  # is the count this waits for.
  private def handle_threads_reach?(count)
    100.times do
      GC.start
      return true if handle_threads == count

      sleep 0.05
    end
    false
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

    assert handle_threads_reach?(before + 3), "#{handle_threads} threads for #{before} before and 3 handles"
    show_and_forget(5)

    assert handle_threads_reach?(before + 3), "#{handle_threads} threads for #{before} before and 3 handles kept"
    assert_equal 3, kept.size
  end

  # notify-rust's get_capabilities and get_server_information ask the
  # server through dbus-rs while DBUSRS is set (src/xdg/mod.rs:507-518,
  # :541-552; src/xdg/dbus_rs.rs:121-153).
  def test_capabilities_and_server_information_come_through_dbus_rs
    assert_equal NotifyRust::DbusStack::Dbus, NotifyRust.dbus_stack
    info = NotifyRust.get_server_information

    assert_includes NotifyRust.get_capabilities, "actions"
    assert_equal %w[dunst knopwob 1.2], [info.name, info.vendor, info.spec_version]
    assert_equal 'ServerInformation { name: "dunst", vendor: "knopwob", version: "' \
      "#{info.version}\", spec_version: \"1.2\" }", info.debug
  end

  # handle_action listens for the ActionInvoked signal with dbus-rs
  # (src/xdg/dbus_rs.rs:162-232). The action "default" and a named one reach
  # the closure as Custom, and a close as Closed, through
  # action_response_adapter (src/xdg/mod.rs:620-630).
  def test_handle_action_yields_each_response_through_dbus_rs
    id = notification("click me").action("clicked_a", "button a").show.id
    sender = once_listening { Server.signal("ActionInvoked", "uint32:#{id}", "string:clicked_a") }
    responses = []
    NotifyRust.handle_action(id) { |response| responses << response }
    sender.join
    id = notification("click me too").action("default", "default").show.id
    sender = once_listening { Server.signal("ActionInvoked", "uint32:#{id}", "string:default") }
    NotifyRust.handle_action(id) { |response| responses << response }
    sender.join
    id = notification("close me").show.id
    sender = once_listening { Server.signal("NotificationClosed", "uint32:#{id}", "uint32:2") }
    NotifyRust.handle_action(id) { |response| responses << response }
    sender.join

    assert_equal [
      [NotifyRust::ActionResponse::Custom, ["clicked_a"]],
      [NotifyRust::ActionResponse::Custom, ["default"]],
      [NotifyRust::ActionResponse::Closed, [NotifyRust::CloseReason::Dismissed]],
], responses.map { |response| [response.class, response.to_a] }
  end

  # The bytes of every Notify call that reaches the bus while the block
  # runs, as dbus-monitor prints them. The monitor is ready once a marker
  # signal sent after it started has come back, and has seen everything
  # the block sent once a second marker has.
  private def notify_calls_during
    monitor = IO.popen(["dbus-monitor", "--session"], err: %i[child out])
    seen = +""
    reader = Thread.new { monitor.each_line { |line| seen << line } }
    await_marker = lambda do |name|
      200.times do
        Server.run("dbus-send", "--session", "--type=signal", "/ferro/test", "org.ferro.Test.#{name}")
        break if seen.include?("member=#{name}")

        sleep 0.05
      end
      assert_includes seen, "member=#{name}", "dbus-monitor did not see the #{name} marker"
    end
    await_marker.call("Ready")
    yield
    await_marker.call("Done")
    seen.dup
  ensure
    Process.kill(:TERM, monitor.pid) if monitor
    reader&.join
    monitor&.close
  end

  # An image hint reads SPEC_VERSION, which asks the server through
  # dbus-rs while DBUSRS is set (src/lib.rs:237-244) and names the
  # hint's key from the answer (src/image.rs:169-175): "image-data" for
  # the server's 1.2, "image_data" for the 1.1 that notify-rust falls back
  # to when the server does not answer. The value is lazy and lasts for the
  # process, so a child Ruby reads it afresh.
  def test_an_image_hint_names_its_key_from_the_servers_spec_version_through_dbus_rs
    shown = nil
    calls = notify_calls_during do
      shown, = in_child(<<~RUBY, "DBUSRS" => "1")
        rust = Ferro::NotifyRust
        image = rust::Image.from_rgb(8, 8, "\\x80".b * (8 * 8 * 3))
        rust::Notification.new.summary("image").hint(rust::Hint::ImageData.new(image)).show.id.positive?
      RUBY
    end

    assert shown
    assert_includes calls, 'string "image-data"'
    refute_includes calls, 'string "image_data"'
  end

  # When the server does not answer, SPEC_VERSION is notify-rust's 1.1
  # (src/lib.rs:243), whatever the server's own version.
  def test_spec_version_falls_back_to_1_1_when_dbus_rs_cannot_ask
    version, = in_child("Ferro::NotifyRust::SPEC_VERSION.debug", "DBUSRS" => "1",
      "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/ferro-bus")
    answered, = in_child("Ferro::NotifyRust::SPEC_VERSION.debug", "DBUSRS" => "1")

    assert_equal "Version { major: 1, minor: 1 }", version
    assert_equal "Version { major: 1, minor: 2 }", answered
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

  # The same holds for the other three calls that reach the bus: each
  # opens a private dbus-rs connection (src/xdg/dbus_rs.rs:121-170).
  def test_without_a_bus_the_queries_and_handle_action_raise_error_dbus
    outcome, = in_child(<<~RUBY, "DBUSRS" => "1", "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/ferro-bus")
      rust = Ferro::NotifyRust
      [-> { rust.get_capabilities }, -> { rust.get_server_information }, -> { rust.handle_action(1) { } }].map do |call|
        call.call
      rescue rust::Error => e
        [e.class.name, e.debug.to_s.start_with?("Error { kind: Dbus(")]
      end
    RUBY

    assert_equal [["Ferro::NotifyRust::Error::Dbus", true]] * 3, outcome
  end
end
