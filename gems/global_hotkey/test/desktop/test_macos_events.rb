# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# The handler these tests dispatch to is Carbon's, which only macOS has,
# so the file runs there and nowhere else.
return unless HotkeySuite::PLATFORM == :macos

# Hotkey events on macOS, each in a child process, whose main thread makes
# the manager, as global-hotkey asks (src/lib.rs:15-18).
#
# A press reaches global-hotkey as a Carbon event: the window server
# matches the key against the table RegisterEventHotKey fills, and Carbon
# hands the application's event target a kEventClassKeyboard event of kind
# kEventHotKeyPressed or kEventHotKeyReleased, whose direct object is the
# EventHotKeyID registered with the key. global-hotkey's handler, which
# GlobalHotKeyManager.new installs on that target (macos/mod.rs:51-83),
# reads that id and sends the event on (:332-386). The child builds that
# very event with Carbon's CreateEvent and SetEventParameter, through
# Fiddle, and dispatches it with SendEventToEventTarget, so the crate's
# handler and the gem's delivery run for real, synchronously, and need no
# permission. SendEventToEventTarget answers noErr only when a handler
# took the event, and eventNotHandledErr (-9874) when none did, so the
# statuses show the crate's handler ran.
#
# The window server's match is left out. A key posted with CGEventPost did
# not fire the hotkey on GitHub's macOS 26 runner, where the process may
# post, and Apple documents no rule for when a posted key reaches the
# hotkey table, so no test here can count on it.
class TestMacosEvents < Minitest::Test
  include HotkeySuite

  # The child's Fiddle bindings: Carbon's event functions, and
  # CoreGraphics's check for permission to watch input.
  PRELUDE = <<~RUBY
    require "fiddle"
    G = Ferro::GlobalHotkey
    CG = Fiddle.dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    CARBON = Fiddle.dlopen("/System/Library/Frameworks/Carbon.framework/Carbon")
    def carbon(name, args, ret) = Fiddle::Function.new(CARBON[name], args, ret)
    LISTEN_ACCESS = Fiddle::Function.new(CG["CGPreflightListenEventAccess"], [], Fiddle::TYPE_CHAR)
    CREATE_EVENT = carbon("CreateEvent", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_UINT32_T, Fiddle::TYPE_UINT32_T,
      Fiddle::TYPE_DOUBLE, Fiddle::TYPE_UINT32_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT32_T)
    SET_PARAMETER = carbon("SetEventParameter", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_UINT32_T, Fiddle::TYPE_UINT32_T,
      Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT32_T)
    SEND = carbon("SendEventToEventTarget", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP], Fiddle::TYPE_INT32_T)
    APPLICATION_TARGET = carbon("GetApplicationEventTarget", [], Fiddle::TYPE_VOIDP)
    RELEASE_EVENT = carbon("ReleaseEvent", [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOID)

    # The four-character codes global-hotkey uses (macos/ffi.rs:63-72):
    # kEventClassKeyboard, kEventHotKeyPressed and kEventHotKeyReleased,
    # kEventParamDirectObject, and typeEventHotKeyID; and the signature it
    # registers its hotkeys with (macos/mod.rs:112-122).
    KEYBOARD = "keyb".unpack1("N")
    KINDS = { Pressed: 5, Released: 6 }.freeze
    DIRECT_OBJECT = "----".unpack1("N")
    HOTKEY_ID_TYPE = "hkid".unpack1("N")
    SIGNATURE = "htrs".unpack1("N")

    # Dispatches the Carbon event a press or release of the hotkey +id+
    # becomes, and returns SendEventToEventTarget's status.
    def dispatch(id, state)
      out = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP, Fiddle::RUBY_FREE)
      created = CREATE_EVENT.call(nil, KEYBOARD, KINDS.fetch(state), 0.0, 0, out)
      raise "CreateEvent failed: \#{created}" unless created.zero?

      event = out.ptr
      begin
        # EventHotKeyID: an OSType signature, then a UInt32 id
        # (macos/ffi.rs:78-81).
        hotkey_id = [SIGNATURE, id].pack("L2")
        set = SET_PARAMETER.call(event, DIRECT_OBJECT, HOTKEY_ID_TYPE, hotkey_id.bytesize, hotkey_id)
        raise "SetEventParameter failed: \#{set}" unless set.zero?

        SEND.call(event, APPLICATION_TARGET.call)
      ensure
        RELEASE_EVENT.call(event)
      end
    end

    # What reading +events+ with +read+ comes to: "stopped" at the end of
    # the iteration, "event" for an event.
    def outcome(events, read)
      events.public_send(read)
      "event"
    rescue StopIteration
      "stopped"
    end

    MANAGER = G::GlobalHotKeyManager.new
    HOTKEY = G::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F19")
    # global-hotkey 0.11.0's handler answers the id of a hotkey the manager
    # holds and no other (macos/mod.rs:365-367), so the hotkey is registered.
    MANAGER.register(HOTKEY)
  RUBY

  # The prelude of a child that makes no manager and registers nothing, so
  # no handler is on the application's target until the script makes one.
  NO_MANAGER = PRELUDE.sub("MANAGER = G::GlobalHotKeyManager.new\n", "").sub("MANAGER.register(HOTKEY)\n", "")

  # Runs the main thread's run loop, where global-hotkey's repeat timer is
  # scheduled (macos/mod.rs:490), for +seconds+ through CoreFoundation, as
  # an application's event loop does. A repeat comes only while it runs.
  RUN_LOOP = <<~RUBY
    CF = Fiddle.dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    CREATE_STRING = Fiddle::Function.new(CF["CFStringCreateWithCString"],
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_UINT32_T], Fiddle::TYPE_VOIDP)
    RUN_IN_MODE = Fiddle::Function.new(CF["CFRunLoopRunInMode"],
      [Fiddle::TYPE_VOIDP, Fiddle::TYPE_DOUBLE, Fiddle::TYPE_CHAR], Fiddle::TYPE_INT32_T)
    # kCFRunLoopDefaultMode's value is its own name; 0x08000100 is
    # kCFStringEncodingUTF8.
    DEFAULT_MODE = CREATE_STRING.call(nil, "kCFRunLoopDefaultMode", 0x08000100)
    def run_loop(seconds)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        RUN_IN_MODE.call(DEFAULT_MODE, 0.1, 0)
        sleep 0.01
      end
    end
    def described(receiver)
      receiver.try_iter.map(&:debug)
    end
  RUBY

  def test_the_receiver_gets_the_press_and_the_release
    (statuses, id, events), = in_child(PRELUDE + <<~RUBY)
      statuses = %i[Pressed Released].map { |state| dispatch(HOTKEY.id, state) }
      [statuses, HOTKEY.id, G::GlobalHotKeyEvent.receiver.try_iter.map(&:debug)]
    RUBY

    assert_equal [0, 0], statuses
    assert_equal ["GlobalHotKeyEvent { id: #{id}, state: Pressed }", "GlobalHotKeyEvent { id: #{id}, state: Released }"],
      events
  end

  def test_the_handler_gets_the_events_and_the_receiver_none
    (statuses, id, events, leftover), = in_child(PRELUDE + <<~RUBY)
      queue = Thread::Queue.new
      G::GlobalHotKeyEvent.set_event_handler { |event| queue << event }
      statuses = %i[Pressed Released].map { |state| dispatch(HOTKEY.id, state) }
      events = Array.new(2) { queue.pop(timeout: 10) }.compact
      [statuses, HOTKEY.id, events.map(&:debug), G::GlobalHotKeyEvent.receiver.try_iter.to_a.size]
    RUBY

    assert_equal [0, 0], statuses
    assert_equal ["GlobalHotKeyEvent { id: #{id}, state: Pressed }", "GlobalHotKeyEvent { id: #{id}, state: Released }"],
      events
    assert_equal 0, leftover
  end

  # crossbeam's TryIter is not fused (src/channel.rs:1297-1309): its next
  # calls try_recv again after a None. One TryIter, ended on the empty
  # channel, answers the events global-hotkey's handler sends later, by
  # next, by peek then next, and by next_values and peek_values. Enumerator's
  # four would raise StopIteration until rewind, so this fails if TryIter's
  # overrides are removed.
  def test_a_try_iter_that_has_ended_answers_the_events_the_crate_sends_after
    (statuses, id, ended, taken, peeked, next_peeked, values), = in_child(PRELUDE + <<~RUBY)
      events = G::GlobalHotKeyEvent.receiver.try_iter
      ended = [:next, :peek, :next_values, :peek_values].map { |read| outcome(events, read) }
      statuses = [dispatch(HOTKEY.id, :Pressed)]
      taken = events.next.debug
      ended << outcome(events, :next)
      statuses << dispatch(HOTKEY.id, :Released)
      peeked = events.peek.debug
      next_peeked = events.next.debug
      ended << outcome(events, :next_values)
      statuses << dispatch(HOTKEY.id, :Pressed)
      values = [events.peek_values.map(&:debug), events.next_values.map(&:debug)]
      [statuses, HOTKEY.id, ended, taken, peeked, next_peeked, values]
    RUBY

    assert_equal [0, 0, 0], statuses
    assert_equal %w[stopped stopped stopped stopped stopped stopped], ended
    assert_equal "GlobalHotKeyEvent { id: #{id}, state: Pressed }", taken
    assert_equal "GlobalHotKeyEvent { id: #{id}, state: Released }", peeked
    assert_equal peeked, next_peeked
    assert_equal [["GlobalHotKeyEvent { id: #{id}, state: Pressed }"]] * 2, values
  end

  # Without a manager no handler is on the application's target, so the
  # same events go unhandled and nothing arrives: what the tests above
  # receive comes from global-hotkey's handler, not from the dispatch.
  def test_without_a_manager_the_events_go_unhandled
    (statuses, events), = in_child(NO_MANAGER + <<~RUBY)
      statuses = %i[Pressed Released].map { |state| dispatch(HOTKEY.id, state) }
      [statuses, G::GlobalHotKeyEvent.receiver.try_iter.to_a]
    RUBY

    assert_equal [[-9874, -9874], []], [statuses, events]
  end

  # The handler answers the id of a hotkey the manager holds
  # (macos/mod.rs:365-367): an id nobody registered goes unhandled, and
  # nothing arrives.
  def test_an_unregistered_hotkeys_event_goes_unhandled
    (statuses, events), = in_child(PRELUDE + <<~RUBY)
      other = G::Hotkey::HotKey.new(HOTKEY.mods, G::Hotkey::Code::F17)
      statuses = %i[Pressed Released].map { |state| dispatch(other.id, state) }
      [statuses, G::GlobalHotKeyEvent.receiver.try_iter.to_a]
    RUBY

    assert_equal [[-9874, -9874], []], [statuses, events]
  end

  # A manager the collector freed is dropped by the next call into the gem
  # (owned.rs), and its Drop unregisters its hotkeys and then removes its
  # Carbon handler (macos/mod.rs:312-330). Until that call the handler
  # stays and answers the freed manager's id, which the first dispatch
  # shows. After it, nothing answers the id, and the hotkey is free for
  # another manager to take. If the gem never ran the drop, the stale
  # handler would still answer and the hotkey would still be held. A second
  # manager's handler answers only the ids that manager holds
  # (macos/mod.rs:365-367), so its presence does not stand in for the
  # freed one's.
  def test_a_freed_managers_handler_is_removed_by_the_next_call_into_the_gem
    result, = in_child(NO_MANAGER + <<~RUBY)
      klass = G::GlobalHotKeyManager
      native = G.const_get(:Native)::Manager
      def make = (G::GlobalHotKeyManager.new.register(HOTKEY); nil)
      left = -> { ObjectSpace.each_object(klass).any? || ObjectSpace.each_object(native).any? }
      make
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 20
      # The collector runs on another thread, which frees the manager
      # there; the drop waits for the next call into the gem.
      Thread.new do
        while left.call && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
          GC.start(full_mark: true, immediate_sweep: true)
        end
      end.join
      if left.call
        nil
      else
        receiver = G::GlobalHotKeyEvent.receiver
        before = dispatch(HOTKEY.id, :Pressed)
        other = klass.new
        after = %i[Released Pressed].map { |state| dispatch(HOTKEY.id, state) }
        held = begin
          other.register(HOTKEY)
          nil
        rescue G::Error::AlreadyRegistered => e
          e.class.name
        end
        again = %i[Pressed Released].map { |state| dispatch(HOTKEY.id, state) }
        [before, after, held, again, receiver.try_iter.map(&:debug), HOTKEY.id]
      end
    RUBY
    flunk "the collector kept the freed manager for 20 s" if result.nil?

    before, after, held, again, events, id = result
    assert_equal 0, before, "before the drop the freed manager's handler answers"
    assert_equal [-9874, -9874], after, "the freed manager's handler is gone"
    assert_nil held, "the freed manager's hotkey is unregistered"
    assert_equal [0, 0], again, "the new manager's handler answers the hotkey it holds"
    assert_equal %w[Pressed Pressed Released].map { |state| "GlobalHotKeyEvent { id: #{id}, state: #{state} }" }, events
  end

  # A press while the hotkey is held already sends nothing more
  # (macos/mod.rs:370-372), and a hotkey that does not repeat sends its
  # one press, whatever the main run loop does.
  def test_a_hotkey_that_does_not_repeat_sends_one_press_and_one_release
    (statuses, id, events), = in_child(PRELUDE + RUN_LOOP + <<~RUBY)
      statuses = [dispatch(HOTKEY.id, :Pressed), dispatch(HOTKEY.id, :Pressed)]
      run_loop(3.5)
      statuses << dispatch(HOTKEY.id, :Released)
      [statuses, HOTKEY.id, described(G::GlobalHotKeyEvent.receiver)]
    RUBY

    assert_equal [0, 0, 0], statuses
    assert_equal ["GlobalHotKeyEvent { id: #{id}, state: Pressed }", "GlobalHotKeyEvent { id: #{id}, state: Released }"],
      events
  end

  # A hotkey with repeat gets a timer on the main run loop at its press,
  # which fires after the system's key repeat delay and then at its
  # interval (macos/mod.rs:375-377, :463-492), and the release ends it.
  # Without the run loop running, the timer fires nothing: the press is
  # the only event, which is why a macOS program needs an event loop for
  # repeats, as for every event.
  def test_a_repeating_hotkey_repeats_its_press_while_the_main_run_loop_runs
    (id, pressed, stalled, repeats, released, after), = in_child(PRELUDE + RUN_LOOP + <<~RUBY)
      repeating = G::Hotkey::HotKey.new_with_repeat(HOTKEY.mods, G::Hotkey::Code::F18, true)
      MANAGER.register(repeating)
      receiver = G::GlobalHotKeyEvent.receiver
      dispatch(repeating.id, :Pressed)
      pressed = described(receiver)
      sleep 1.5
      stalled = described(receiver)
      run_loop(3.5)
      repeats = described(receiver)
      dispatch(repeating.id, :Released)
      released = described(receiver)
      run_loop(1.5)
      after = described(receiver)
      [repeating.id, pressed, stalled, repeats, released, after]
    RUBY

    press = "GlobalHotKeyEvent { id: #{id}, state: Pressed }"
    assert_equal [press], pressed
    assert_equal [], stalled
    refute_empty repeats
    assert_equal [press], repeats.uniq
    assert_equal ["GlobalHotKeyEvent { id: #{id}, state: Released }"], released
    assert_equal [], after
  end

  # A media key makes global-hotkey install a CGEventTap
  # (macos/mod.rs:175-182, :218-237), which macOS refuses a process that
  # may not watch input; global-hotkey then returns
  # FailedToWatchMediaKeyEvent. The child asks first and skips, without
  # registering, when this process may watch input, since the tap would
  # then take the media keys of the whole session. A macOS that grants
  # the tap anyway is reported as a skip too, after unregistering.
  def test_a_media_key_without_input_access_fails_to_watch
    outcome, = in_child(PRELUDE + <<~RUBY)
      media = G::Hotkey::HotKey.new(nil, G::Hotkey::Code::MediaPlayPause)
      if LISTEN_ACCESS.call == 1
        :may_listen
      else
        begin
          MANAGER.register(media)
          MANAGER.unregister(media)
          :tap_allowed
        rescue G::Error::FailedToWatchMediaKeyEvent => e
          [e.class.name, e.message, e.debug]
        end
      end
    RUBY
    skip "this process may watch input, so the media-key tap would succeed" if outcome == "may_listen"
    skip "this macOS allowed the media-key tap without input access" if outcome == "tap_allowed"

    assert_equal [
      "Ferro::GlobalHotkey::Error::FailedToWatchMediaKeyEvent",
      "Failed to watch media key event",
      "FailedToWatchMediaKeyEvent",
], outcome
  end
end
