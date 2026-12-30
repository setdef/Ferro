# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# macOS's default build has these notifications and no other build does, so the
# file runs there and nowhere else.
return unless NotifySuite::NS

# Notifications shown on macOS, through mac-notification-sys. A
# notification sent from a process the notification center does not know is
# seldom confirmed delivered: mac-notification-sys then gives up after two
# seconds and reports it auto-dismissed (objc/notify.m:57-67, :82-107, :138-161), which is
# what lets these tests wait without a person. The child also removes any
# delivered notification each half second, so a Mac that does show one
# still ends the wait. test_macos.rb has the rest of the macOS API.
class TestMacOSNotifications < Minitest::Test
  include NotifySuite

  # The title every test notification carries, so the sweeper removes
  # only these.
  TITLE = "ferro-notify_rust test"

  # Removes this suite's delivered notifications, found by TITLE, every
  # half second, so a wait on a Mac that shows the notification still
  # ends. The app the notifications come from (Finder by default) may hold
  # notifications of the user's own, so it leaves every other one alone.
  # Uses AppKit through Fiddle, inside an autorelease pool, from a Ruby
  # thread, while the wait runs the main thread's loop.
  SWEEPER = <<~RUBY
    require "fiddle"
    objc = Fiddle.dlopen("/usr/lib/libobjc.A.dylib")
    Fiddle.dlopen("/System/Library/Frameworks/Foundation.framework/Foundation")
    pointer = Fiddle::TYPE_VOIDP
    message = objc["objc_msgSend"]
    send = Fiddle::Function.new(message, [pointer, pointer], pointer)
    count = Fiddle::Function.new(message, [pointer, pointer], Fiddle::TYPE_LONG)
    at = Fiddle::Function.new(message, [pointer, pointer, Fiddle::TYPE_LONG], pointer)
    remove = Fiddle::Function.new(message, [pointer, pointer, pointer], Fiddle::TYPE_VOID)
    get_class = Fiddle::Function.new(objc["objc_getClass"], [pointer], pointer)
    selector = Fiddle::Function.new(objc["sel_registerName"], [pointer], pointer)
    push = Fiddle::Function.new(objc["objc_autoreleasePoolPush"], [], pointer)
    pop = Fiddle::Function.new(objc["objc_autoreleasePoolPop"], [pointer], Fiddle::TYPE_VOID)
    sweep = lambda do
      pool = push.call
      center = send.call(get_class.call("NSUserNotificationCenter"), selector.call("defaultUserNotificationCenter"))
      delivered = send.call(center, selector.call("deliveredNotifications"))
      count.call(delivered, selector.call("count")).times.map { |index| at.call(delivered, selector.call("objectAtIndex:"), index) }
        .select do |each|
          title = send.call(each, selector.call("title"))
          !title.null? && send.call(title, selector.call("UTF8String")).to_s == #{TITLE.dump}
        end
        .each { |each| remove.call(center, selector.call("removeDeliveredNotification:"), each) }
    ensure
      pop.call(pool)
    end
    $ticks = 0
    Thread.new do
      loop do
        sleep 0.05
        $ticks += 1
        sweep.call if ($ticks % 10).zero?
      end
    end
  RUBY

  # show without a block drops the handle, which sends at once, as Rust
  # drops a handle it never binds; the handle is then used up, and every
  # call on it raises IOError, as a closed IO does, before it waits. A wait
  # without a block raises ArgumentError before it takes the handle.
  def test_show_without_a_block_sends_and_leaves_a_spent_handle
    outcome, = in_child(<<~RUBY)
      handle = Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump}).show
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raised = [
        -> { handle.wait_for_action { |action| action } },
        -> { handle.wait_for_response { |response| response } },
        -> { handle.on_close { |reason| reason } },
        -> { handle.debug },
        -> { handle.wait_for_action },
      ].map do |call|
        call.call
        nil
      rescue IOError, ArgumentError => e
        [e.class.name, e.message]
      end
      [handle.class.name, raised, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started]
    RUBY

    assert_equal "Ferro::NotifyRust::NotificationHandle", outcome[0]
    spent = ["IOError", "Ferro::NotifyRust::NotificationHandle consumed by Builder#show"]

    assert_equal [spent, spent, spent, spent], outcome[1].first(4)
    assert_equal "ArgumentError", outcome[1].last.first
    assert_operator outcome[2], :<, 0.5
  end

  # A wait on the main thread runs the main run loop itself, with Ruby's
  # lock released, so another Ruby thread counts on meanwhile. The wait
  # takes the handle, as notify-rust's takes self, so a second raises
  # IOError, and the end of the block does not send again.
  def test_waits_on_the_main_thread_release_the_gvl_and_spend_the_handle
    outcome, = in_child(<<~RUBY)
      #{SWEEPER}
      Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump}).action("ok", "OK").show do |handle|
        debug = handle.debug
        before = $ticks
        actions = []
        handle.wait_for_action { |action| actions << action }
        ticked = $ticks - before
        second = begin
          handle.wait_for_action { |action| actions << action }
        rescue IOError => e
          e.message
        end
        [actions, ticked, second, debug]
      end
    RUBY

    assert_equal ["__closed"], outcome[0]
    assert_operator outcome[1], :>=, 10, "the other thread ran while the wait blocked"
    assert_equal "Ferro::NotifyRust::NotificationHandle consumed by NotificationHandle#wait_for_action", outcome[2]
    assert_match(/\ANotificationHandle \{ notification: Some\(Notification \{ appname: /, outcome[3])
  end

  # A wait on the main thread runs the main run loop while it waits, and a
  # wait on another thread hears its answer through that loop too, so the
  # other thread's wait ends while the main thread waits, and not before
  # the main thread's first wait starts to run the loop. Once no wait runs
  # the loop, the other thread's wait hears nothing, so the main thread
  # waits on one notification after another until the other's wait ends.
  #
  # How soon a notification goes away depends on whether macOS confirms its
  # delivery. Unconfirmed, mac-notification-sys gives up on it after two
  # seconds. Confirmed, it reports the notification gone at its next look
  # once the center no longer lists it, which a session that never lists
  # one makes the first look: another thread's wait looks every half second
  # from the main run loop (objc/notify.m:82-161), and on a Mac under load
  # it ended 0.6 s after its notification was shown.
  def test_a_wait_on_the_main_thread_runs_the_loop_another_threads_wait_needs
    outcome, = in_child(<<~RUBY)
      #{SWEEPER}
      clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      started = clock.call
      reasons = []
      other = Thread.new do
        Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump}).show do |handle|
          handle.on_close { |reason| reasons << [reason.debug, clock.call - started] }
        end
      end
      sleep 0.5
      actions = []
      looping = nil
      while other.alive? && clock.call - started < 20
        Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump}).show do |handle|
          looping ||= clock.call - started
          handle.wait_for_action { |action| actions << action }
        end
      end
      [actions.uniq, looping, other.join(0) ? reasons : "waiting"]
    RUBY

    actions, looping, other = outcome

    assert_equal ["__closed"], actions
    assert_equal 1, other.size, "the other thread's wait: #{other.inspect}"
    assert_match(/\A(Expired|Dismissed)\z/, other.first.first)
    assert_operator other.first.last, :>=, looping, "the other thread's wait ended before the main thread ran the loop"
  end

  # A notification with a reply field, whose text field replaces its
  # actions, waits for the user as any other does; unanswered, it closes.
  def test_a_reply_notification_waits_and_reports_an_unanswered_one
    outcome, = in_child(<<~RUBY)
      #{SWEEPER}
      notification = Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump})
        .reply("Where to?").action("ignored", "Ignored").close_button("Not now")
      responses = []
      notification.show { |handle| handle.wait_for_response { |response| responses << response } }
      responses.map(&:debug)
    RUBY

    assert_equal 1, outcome.size
    assert_match(/\AClosed\((Expired|Dismissed)\)\z/, outcome.first)
  end

  def test_wait_for_response_and_on_close_report_an_unanswered_notification
    outcome, = in_child(<<~RUBY)
      #{SWEEPER}
      notification = Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump})
      responses = []
      notification.show { |handle| handle.wait_for_response { |response| responses << response } }
      notification.show { |handle| handle.on_close { |reason| responses << reason } }
      responses.map(&:debug)
    RUBY

    assert_equal 2, outcome.size
    assert_match(/\AClosed\((Expired|Dismissed)\)\z/, outcome.first)
    assert_match(/\A(Expired|Dismissed)\z/, outcome.last)
  end

  # NotificationHandle.new holds a copy of the notification, as show
  # makes one (src/macos/nsusernotifications.rs:14-20, :268-273): its block
  # is the handle's scope, and a wait inside it sends; without a block it
  # sends at once and returns the handle used up.
  def test_notification_handle_new_holds_a_copy_as_show_does
    outcome, = in_child(<<~RUBY)
      #{SWEEPER}
      notification = Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump})
      handles = Ferro::NotifyRust::NotificationHandle
      inside = handles.new(notification) do |handle|
        notification.summary("changed after new")
        debug = handle.debug
        actions = []
        handle.wait_for_action { |action| actions << action }
        [debug, actions]
      end
      spent = handles.new(notification)
      raised = [-> { spent.debug }, -> { handles.new(nil) }, -> { handles.new("summary") }].map do |call|
        call.call
      rescue IOError, TypeError => e
        [e.class.name, e.message]
      end
      [inside, raised]
    RUBY

    assert_includes outcome[0][0], %(summary: "#{TITLE}")
    assert_equal ["__closed"], outcome[0][1]
    assert_equal [
      ["IOError", "Ferro::NotifyRust::NotificationHandle consumed by NotificationHandle.new"],
      ["TypeError", "no implicit conversion of nil into Ferro::NotifyRust::Notification"],
      ["TypeError", "no implicit conversion of String into Ferro::NotifyRust::Notification"],
    ], outcome[1]
  end

  # NotificationHandle.new makes a handle in the class it is called on, as
  # Class#new does (docs/contributors/design/translation.md, "A class method
  # that makes a value"), with and without a block.
  def test_notification_handle_new_on_a_subclass_answers_an_instance_of_it
    outcome, = in_child(<<~RUBY)
      #{SWEEPER}
      named = Class.new(Ferro::NotifyRust::NotificationHandle)
      notification = Ferro::NotifyRust::Notification.new.summary(#{TITLE.dump})
      inside = named.new(notification) { |handle| handle.instance_of?(named) }
      [named.new(notification).instance_of?(named), inside]
    RUBY

    assert_equal [true, true], outcome
  end
end
