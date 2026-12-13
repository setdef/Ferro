# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Every call that blocks runs with Ruby's global VM lock released, and never
# with it held (gvl.rs). These
# tests count the releases (gvl.rs RELEASES) rather than time a spinning thread:
# a released lock does not promise another thread runs, since from Ruby 4.0.6 on
# a thread back from a short blocking region takes the lock straight back when
# the thread it woke has not started yet (thread_pthread.c:846-867 and
# :1055-1066 at v4.0.9). test_linux.rb shows other threads running during a
# wait, against a real server.
#
# Each test makes a call that blocks without showing a notification: on
# macOS mac-notification-sys asks AppleScript for an app's bundle
# identifier; on Linux notify-rust asks the session bus for the server's
# specification version, which, with no bus, fails and falls back to 1.1.
# On Windows every call that blocks shows a toast, except one that fails
# first: an empty app_id makes tauri-winrt-notification's
# CreateToastNotifierWithId fail with E_INVALIDARG (HRESULT 0x80070057,
# "applicationId"), before it shows anything, and notify-rust turns the error
# into Error::Msg (notify-rust 4.19.0 src/windows.rs:11-45, tauri-winrt-notification
# 0.8.1 src/lib.rs, Toast#show). The call still runs inside one release.
#
# The count comes from the private Native.gvl_releases, a hook that
# exists only in the repository's build (the test-hooks feature,
# .agents/skills/bind-crate/SKILL.md, Test hooks); the packaged gem has
# none.
class TestGvl < Minitest::Test
  include NotifySuite

  # The call, as Ruby source for a child, and what it returns there.
  CALLS = {
    macos: ['Ferro::NotifyRust.get_bundle_identifier_or_default("Finder")', "com.apple.finder"],
    linux: ["Ferro::NotifyRust.const_get(:Native).spec_version", [1, 1]],
    windows: [<<~RUBY.strip, "Ferro::NotifyRust::Error::Msg"],
      begin
        Ferro::NotifyRust::Notification.new.app_id("").show
      rescue Ferro::NotifyRust::Error => e
        e.class.name
      end
    RUBY
  }.freeze

  # What each call answers inside Exception#backtrace, in the test below. On
  # Windows the call raises there, and setup_exception drops an exception
  # raised in backtrace (the tag it pushes around rb_get_backtrace,
  # eval.c:540-544 at v4.0.9), so no value is left; the count still is.
  ANSWERS_WHILE_RAISING = CALLS.transform_values(&:last).merge(windows: nil).freeze

  # A bus nobody serves, so the Linux call fails fast and falls back.
  NO_BUS = { "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/bus" }.freeze

  # In a child: the Linux call reads notify-rust's SPEC_VERSION, a
  # lazy_static (src/lib.rs:238-244) that keeps the first answer for the
  # process, so made here it would fix the 1.1 fallback for every later
  # test in this process, such as test_spec_version_is_the_servers.
  def test_a_blocking_call_releases_the_lock_once
    call, expected = CALLS.fetch(PLATFORM)
    outcome, = in_child(<<~RUBY, NO_BUS)
      native = Ferro::NotifyRust.const_get(:Native)
      before = native.__send__(:gvl_releases)
      value = #{call}
      [value, native.__send__(:gvl_releases) - before]
    RUBY

    assert_equal [expected, 1], outcome
  end

  # Version is Linux's, so only Linux defines these.
  if PLATFORM == :linux
    # Version.from_str blocks on nothing: notify-rust's FromStr only parses
    # text, so the call keeps the lock and releases it no times. In a child
    # with no bus, so that a read of SPEC_VERSION, which asks the server, would
    # show as a release.
    def test_parsing_a_spec_version_keeps_the_lock
      outcome, = in_child(<<~RUBY, NO_BUS)
        native = Ferro::NotifyRust.const_get(:Native)
        before = native.__send__(:gvl_releases)
        value = Ferro::NotifyRust::Version.from_str("1.3")
        [[value.major, value.minor], native.__send__(:gvl_releases) - before]
      RUBY

      assert_equal [[1, 3], 0], outcome
    end

    # Version#debug blocks on nothing either: miniver's Debug text is built
    # from a Version that FromStr makes, so the call keeps the lock. In a child
    # with no bus, so that a read of SPEC_VERSION would show as a release.
    def test_formatting_a_spec_version_keeps_the_lock
      outcome, = in_child(<<~RUBY, NO_BUS)
        native = Ferro::NotifyRust.const_get(:Native)
        version = Ferro::NotifyRust::Version.from_str("1.3")
        before = native.__send__(:gvl_releases)
        [version.debug, native.__send__(:gvl_releases) - before]
      RUBY

      assert_equal ["Version { major: 1, minor: 3 }", 0], outcome
    end
  end

  # Ruby asks an exception for its backtrace while raising it, with the
  # thread marked as raising (setup_exception, eval.c:542-543, and
  # rb_get_backtrace, error.c:1929, at v4.0.9). A thread so marked runs no
  # interrupts (thread.c:2625), so one made pending there (Thread#wakeup
  # sets the flag, thread.c:2969-2982) stays pending.
  # rb_thread_call_without_gvl2 skips its work while any interrupt is
  # pending (thread.c:320-327), so a gem built on it would retry three
  # times and then run the call with the lock held, stalling every thread. The
  # plain rb_thread_call_without_gvl runs the pending interrupts, which
  # return at once here, and proceeds (thread.c:328-334), so the call runs
  # released, once. The child keeps Ruby's raising state out of this run;
  # a gem that skipped the work forever would spin until the child is
  # killed.
  def test_a_call_made_while_raising_with_an_interrupt_pending_runs_with_the_lock_released
    call, = CALLS.fetch(PLATFORM)
    outcome, = in_child(<<~RUBY, NO_BUS)
      class CallWhileRaising < StandardError
        attr_reader :value, :releases

        def initialize(&call)
          super("call while raising")
          @call = call
        end

        def backtrace
          call, @call = @call, nil
          if call
            native = Ferro::NotifyRust.const_get(:Native)
            before = native.__send__(:gvl_releases)
            begin
              @value = call.call
            ensure
              @releases = native.__send__(:gvl_releases) - before
            end
          end
          super
        end
      end

      begin
        raise CallWhileRaising.new { Thread.current.wakeup; #{call} }
      rescue CallWhileRaising => e
        [e.value, e.releases]
      end
    RUBY

    assert_equal [ANSWERS_WHILE_RAISING.fetch(PLATFORM), 1], outcome
  end
end
