# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The events these tests press come from global-hotkey's X11 thread, so
# the file runs on Linux and nowhere else.
return unless HotkeySuite::PLATFORM == :linux

# Real hotkey events on Linux: a child process registers a hotkey on the
# suite's private X server, xdotool presses it there through XTEST, and
# global-hotkey's X11 thread reports the press and the release. Each runs
# in its own child, as global-hotkey's handler is set once per process.
class TestLinuxEvents < Minitest::Test
  include HotkeySuite

  # The child's setup: a manager and the hotkey, registered, and a way to
  # press it on the private server.
  PRELUDE = <<~RUBY
    G = Ferro::GlobalHotkey
    MANAGER = G::GlobalHotKeyManager.new
    HOTKEY = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F24")
    MANAGER.register(HOTKEY)
    def press
      system("xdotool", "key", "--delay", "100", "ctrl+alt+shift+F24") or raise "xdotool failed"
    end
    # Holds +keys+ down for +seconds+ in one xdotool, so the X server sees
    # one key held, and repeats it, until the same xdotool lets go.
    def hold(keys, seconds)
      system("xdotool", "keydown", keys, "sleep", seconds.to_s, "keyup", keys) or raise "xdotool failed"
    end
    # Reads events until a Released arrives, then the few that might
    # follow it, and answers all of them in order.
    def through_release(receiver)
      events = []
      events << receiver.recv_timeout(10) until events.last&.state&.debug == "Released"
      sleep 0.3
      events + receiver.try_iter.to_a
    end
    def described(events)
      events.map { |event| [event.id, event.state.debug] }
    end
    # What reading +events+ with +read+ comes to: "stopped" at the end of
    # the iteration, "event" for an event.
    def outcome(events, read)
      events.public_send(read)
      "event"
    rescue StopIteration
      "stopped"
    end
    # Waits until the crate's channel holds +count+ events, which the press
    # delivers from global-hotkey's X11 thread.
    def wait_for(receiver, count)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      sleep 0.05 until receiver.len >= count || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      raise "only \#{receiver.len} of \#{count} events arrived" if receiver.len < count
    end
  RUBY

  # How long the repeat tests hold a key, in seconds. The private server
  # repeats a held key after 0.66 s, then every 50 ms (xset q, and 23
  # repeats in a 1.5 s hold), so the hold leaves 0.84 s for a loaded
  # machine to schedule the server and still repeat.
  HOLD = 1.5

  def setup
    require_x_server(press: true)
  end

  private def run_child(script)
    in_child(PRELUDE + script, XServer.env)
  end

  private def press_and_release(id)
    [[id, "Pressed"], [id, "Released"]]
  end

  def test_the_receiver_gets_the_press_and_the_release
    (id, events), = run_child(<<~RUBY)
      press
      receiver = G::GlobalHotKeyEvent.receiver
      events = Array.new(2) { receiver.recv_timeout(10) }
      MANAGER.unregister(HOTKEY)
      [HOTKEY.id, described(events)]
    RUBY

    assert_equal press_and_release(id), events
  end

  # A recv begun with an interrupt pending that Ruby will not run yet
  # waits with the GVL released and returns the event that arrives
  # (HotkeySuite::WHILE_RAISING). The presser presses only once the reader
  # sleeps in the wait, so the event shows it ran during the wait; a wait
  # that held the GVL would never end, and the child would be killed.
  def test_a_recv_begun_while_raising_with_an_interrupt_pending_returns_the_event
    (id, outcome), = run_child(<<~RUBY)
      #{WHILE_RAISING}
      native = G.const_get(:Native)
      reader = Thread.current
      presser = Thread.new do
        Thread.pass until reader.status == "sleep"
        press
      end
      outcome = WhileRaising.run { Thread.current.wakeup; native.receiver_recv(nil) }
      presser.join
      MANAGER.unregister(HOTKEY)
      [HOTKEY.id, [outcome.first, *described([outcome.last])]]
    RUBY

    assert_equal ["ok", [id, "Pressed"]], outcome
  end

  # crossbeam's TryIter is not fused (src/channel.rs:1297-1309): its next
  # calls try_recv again after a None. One TryIter, ended on the empty
  # channel, answers the events global-hotkey's X11 thread delivers later.
  # An Enumerator's next would raise StopIteration until rewind, so this
  # fails if TryIter's override of next is removed.
  def test_a_try_iter_that_has_ended_answers_the_events_the_crate_delivers_after
    (id, ended, events, ended_again), = run_child(<<~RUBY)
      receiver = G::GlobalHotKeyEvent.receiver
      events = receiver.try_iter
      ended = outcome(events, :next)
      press
      wait_for(receiver, 2)
      taken = [events.next, events.next]
      ended_again = outcome(events, :next)
      MANAGER.unregister(HOTKEY)
      [HOTKEY.id, ended, described(taken), ended_again]
    RUBY

    assert_equal "stopped", ended
    assert_equal press_and_release(id), events
    assert_equal "stopped", ended_again
  end

  # peek takes an event out of the channel and keeps it for the next that
  # follows, from the same TryIter that had ended.
  def test_a_try_iter_that_has_ended_peeks_and_then_nexts_the_event_the_crate_delivers
    (id, ended, peeked, taken), = run_child(<<~RUBY)
      receiver = G::GlobalHotKeyEvent.receiver
      events = receiver.try_iter
      ended = outcome(events, :peek)
      press
      wait_for(receiver, 2)
      peeked = events.peek
      taken = [events.next, events.next]
      MANAGER.unregister(HOTKEY)
      [HOTKEY.id, ended, described([peeked]), described(taken)]
    RUBY

    assert_equal "stopped", ended
    assert_equal [press_and_release(id).first], peeked
    assert_equal press_and_release(id), taken
  end

  # next_values and peek_values run through Ruby's external iteration as
  # next and peek do, and read the channel again as they do.
  def test_a_try_iter_that_has_ended_answers_next_values_and_peek_values_after_the_crate_delivers
    (id, ended, peeked, taken), = run_child(<<~RUBY)
      receiver = G::GlobalHotKeyEvent.receiver
      events = receiver.try_iter
      ended = [:next_values, :peek_values].map { |read| outcome(events, read) }
      press
      wait_for(receiver, 2)
      peeked = events.peek_values
      taken = [events.next_values, events.next_values]
      MANAGER.unregister(HOTKEY)
      [HOTKEY.id, ended, described(peeked), described(taken.flatten(1))]
    RUBY

    assert_equal %w[stopped stopped], ended
    assert_equal [press_and_release(id).first], peeked
    assert_equal press_and_release(id), taken
  end

  def test_an_unregistered_hotkey_sends_nothing
    events, = run_child(<<~RUBY)
      MANAGER.unregister(HOTKEY)
      press
      sleep 0.5
      G::GlobalHotKeyEvent.receiver.try_iter.to_a.size
    RUBY

    assert_equal 0, events
  end

  # The handler gets the events instead of the receiver, and a second
  # set_event_handler changes nothing (src/lib.rs:112-124).
  def test_the_first_handler_gets_the_events_and_the_receiver_none
    (id, events, leftover), = run_child(<<~RUBY)
      queue = Thread::Queue.new
      G::GlobalHotKeyEvent.set_event_handler { |event| queue << event }
      G::GlobalHotKeyEvent.set_event_handler { |_| raise "the second handler ran" }
      press
      events = Array.new(2) { queue.pop(timeout: 10) }
      sleep 0.3
      [HOTKEY.id, described(events.compact), G::GlobalHotKeyEvent.receiver.try_iter.to_a.size]
    RUBY

    assert_equal press_and_release(id), events
    assert_equal 0, leftover
  end

  # A callable object is a handler as a block is.
  def test_a_callable_handler_gets_the_events
    (id, events), = run_child(<<~RUBY)
      queue = Thread::Queue.new
      G::GlobalHotKeyEvent.set_event_handler(queue.method(:push))
      press
      [HOTKEY.id, described(Array.new(2) { queue.pop(timeout: 10) }.compact)]
    RUBY

    assert_equal press_and_release(id), events
  end

  # recv_deadline takes a point on the monotonic clock, and returns an
  # event queued before a deadline already past, as crossbeam's does
  # (src/channel.rs:932, flavors' recv try the channel before the time).
  def test_recv_deadline_gets_the_press_and_the_release
    (id, waited, queued), = run_child(<<~RUBY)
      receiver = G::GlobalHotKeyEvent.receiver
      press
      waited = receiver.recv_deadline(Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10)
      press
      sleep 0.3 until receiver.len == 3
      queued = Array.new(3) { receiver.recv_deadline(Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1) }
      [HOTKEY.id, described([waited]), described(queued)]
    RUBY

    assert_equal [[id, "Pressed"]], waited
    assert_equal [[id, "Released"], [id, "Pressed"], [id, "Released"]], queued
  end

  # set_event_handler(nil) keeps events on the receiver, and fixes the
  # choice: a later handler is ignored.
  def test_no_handler_keeps_events_on_the_receiver
    (id, events, called), = run_child(<<~RUBY)
      G::GlobalHotKeyEvent.set_event_handler(nil)
      called = []
      G::GlobalHotKeyEvent.set_event_handler { |event| called << event }
      press
      receiver = G::GlobalHotKeyEvent.receiver
      events = Array.new(2) { receiver.recv_timeout(10) }
      [HOTKEY.id, described(events), called.size]
    RUBY

    assert_equal press_and_release(id), events
    assert_equal 0, called
  end

  # Once global-hotkey sends an event, its cell holds "no handler"
  # (src/lib.rs:126-132), so a handler set after that is ignored.
  def test_a_handler_set_after_an_event_is_ignored
    (id, events, called), = run_child(<<~RUBY)
      receiver = G::GlobalHotKeyEvent.receiver
      press
      2.times { receiver.recv_timeout(10) }
      called = Thread::Queue.new
      G::GlobalHotKeyEvent.set_event_handler { |event| called << event }
      press
      events = Array.new(2) { receiver.recv_timeout(10) }
      [HOTKEY.id, described(events), called.size]
    RUBY

    assert_equal press_and_release(id), events
    assert_equal 0, called
  end

  # An exception in the handler ends its thread, which Ruby reports; later
  # events are dropped, not sent to the receiver.
  def test_a_handler_that_raises_ends_and_later_events_are_dropped
    (status, leftover), errors = run_child(<<~RUBY)
      G::GlobalHotKeyEvent.set_event_handler { |_| raise "handler failed" }
      thread = G::GlobalHotKeyEvent.instance_variable_get(:@handler_thread)
      press
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      sleep 0.05 while thread.alive? && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
      press
      sleep 0.5
      [thread.status.inspect, G::GlobalHotKeyEvent.receiver.try_iter.to_a.size]
    RUBY

    assert_equal ["nil", 0], [status, leftover]
    assert_includes errors, "handler failed"
  end

  # Kernel#loop would rescue a StopIteration and end the thread quietly.
  def test_a_handler_that_raises_stop_iteration_ends_with_a_report
    status, errors = run_child(<<~RUBY)
      G::GlobalHotKeyEvent.set_event_handler { |_| raise StopIteration, "handler stopped" }
      thread = G::GlobalHotKeyEvent.instance_variable_get(:@handler_thread)
      press
      thread.join(10) rescue nil
      thread.status.inspect
    RUBY

    assert_equal "nil", status
    assert_includes errors, "handler stopped"
  end

  # global-hotkey's X11 thread sends a Pressed for each repeat of a held
  # key only when the hotkey repeats (x11/mod.rs:269), and the one Released
  # at the key's release. The private server repeats a held key after its
  # delay (HOLD gives it room), and the presser holds the key through
  # XTEST.
  def test_a_repeating_hotkey_sends_a_press_for_each_repeat_and_one_release
    (id, events), = run_child(<<~RUBY)
      mods = G::Hotkey::Modifiers
      repeating = G::Hotkey::HotKey.new_with_repeat(mods::CONTROL | mods::ALT | mods::SHIFT, G::Hotkey::Code::F19, true)
      MANAGER.register(repeating)
      hold("ctrl+alt+shift+F19", #{HOLD})
      events = through_release(G::GlobalHotKeyEvent.receiver)
      MANAGER.unregister(repeating)
      [repeating.id, described(events)]
    RUBY

    assert_operator events.count([id, "Pressed"]), :>, 1
    assert_equal [[id, "Released"]], events.reject { |event| event == [id, "Pressed"] }
    assert_equal [id, "Released"], events.last
  end

  # The same hold of a hotkey that does not repeat sends its first press
  # and nothing for the server's repeats.
  def test_a_hotkey_that_does_not_repeat_sends_one_press_and_one_release_when_held
    (id, events), = run_child(<<~RUBY)
      mods = G::Hotkey::Modifiers
      steady = G::Hotkey::HotKey.new(mods::CONTROL | mods::ALT | mods::SHIFT, G::Hotkey::Code::F19)
      MANAGER.register(steady)
      hold("ctrl+alt+shift+F19", #{HOLD})
      events = through_release(G::GlobalHotKeyEvent.receiver)
      MANAGER.unregister(steady)
      [steady.id, described(events)]
    RUBY

    assert_equal press_and_release(id), events
  end
end
