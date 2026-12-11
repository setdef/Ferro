# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# A real hotkey event on Windows: a child process registers
# Ctrl+Alt+Shift+F24 on its main thread, presses it with SendInput, and
# runs a message loop with Fiddle, PeekMessageW and DispatchMessageW, so
# WM_HOTKEY reaches global-hotkey's hidden window (windows/mod.rs:161-227).
# The release comes from global-hotkey's own release timer. A runner with
# no interactive desktop injects nothing, and then the test skips; so does
# one that takes the input but delivers no WM_HOTKEY within ten seconds,
# saying so, since no event at all says more about the runner's desktop
# than about the binding. A press without its release fails.
class TestWindowsEvents < Minitest::Test
  include HotkeySuite

  SCRIPT = <<~RUBY
    require "fiddle"
    require "fiddle/import"

    module User32
      extend Fiddle::Importer
      dlload "user32.dll"
      extern "unsigned int SendInput(unsigned int, void*, int)"
      extern "int PeekMessageW(void*, void*, unsigned int, unsigned int, unsigned int)"
      extern "int TranslateMessage(void*)"
      extern "long long DispatchMessageW(void*)"
    end

    G = Ferro::GlobalHotkey
    manager = G::GlobalHotKeyManager.new
    hotkey = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F24")
    manager.register(hotkey)

    # An INPUT for a key (winuser.h): type 1 (INPUT_KEYBOARD), then a
    # KEYBDINPUT at offset 8, 40 bytes in all on x64.
    keys = [0x11, 0x12, 0x10, 0x87] # VK_CONTROL, VK_MENU, VK_SHIFT, VK_F24
    inputs = keys.map { |vk| [vk, 0] } + keys.reverse.map { |vk| [vk, 2] } # 2: KEYEVENTF_KEYUP
    buffer = inputs.map { |vk, flags| [1, 0, vk, 0, flags, 0, 0, 0, 0].pack("L L S S L L L Q Q") }.join
    sent = User32.SendInput(inputs.size, Fiddle::Pointer[buffer], 40)

    events = []
    if sent == inputs.size
      message = Fiddle::Pointer.malloc(48, Fiddle::RUBY_FREE)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      receiver = G::GlobalHotKeyEvent.receiver
      while events.size < 2 && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        while User32.PeekMessageW(message, nil, 0, 0, 1) != 0 # PM_REMOVE
          User32.TranslateMessage(message)
          User32.DispatchMessageW(message)
        end
        events.concat(receiver.try_iter.to_a)
        sleep 0.02
      end
    end
    manager.unregister(hotkey)
    [sent, inputs.size, hotkey.id, events.map { |event| [event.id, event.state.debug] }]
  RUBY

  def test_sendinput_delivers_the_press_and_the_release
    skip_unless_platform(:windows)

    (sent, wanted, id, events), = in_child(SCRIPT)
    skip "SendInput injected #{sent} of #{wanted} inputs: no interactive desktop" unless sent == wanted
    skip "SendInput injected every input, but no WM_HOTKEY arrived in 10 s: this desktop does not deliver hotkeys" if events.empty?

    assert_equal [[id, "Pressed"], [id, "Released"]],
      events
  end

  # The child's setup for the tests that drive global-hotkey's message
  # loop. SendInput fails on a private desktop, so these tests post
  # WM_HOTKEY, the message Windows sends when a registered hotkey is
  # pressed, to the manager's hidden window, and dispatch it from the
  # thread that made the window, as the crate's loop expects
  # (windows/mod.rs:161-227). The crate's window procedure then sends the
  # press through its channel, and its release timer sends the release,
  # which GetAsyncKeyState reports for a key nobody holds
  # (windows/mod.rs:205-221). The window is found by the class name
  # global-hotkey gives it (windows/mod.rs:37).
  POSTED = <<~RUBY
    require "fiddle"
    require "fiddle/import"

    module User32
      extend Fiddle::Importer
      dlload "user32.dll"
      extern "void* FindWindowW(void*, void*)"
      extern "int PostMessageW(void*, unsigned int, unsigned long long, long long)"
      extern "int PeekMessageW(void*, void*, unsigned int, unsigned int, unsigned int)"
      extern "int TranslateMessage(void*)"
      extern "long long DispatchMessageW(void*)"
    end

    G = Ferro::GlobalHotkey
    MANAGER = G::GlobalHotKeyManager.new
    HOTKEY = G::Hotkey::HotKey.from_str("ctrl+alt+shift+F24")
    MANAGER.register(HOTKEY)
    CLASS = Fiddle::Pointer["global_hotkey_app\0".encode("UTF-16LE").b]
    MESSAGE = Fiddle::Pointer.malloc(48, Fiddle::RUBY_FREE)

    # Posts the message Windows posts for HOTKEY: WM_HOTKEY, the hotkey's
    # id, and its modifiers (MOD_ALT, MOD_CONTROL, MOD_SHIFT) and virtual
    # key (VK_F24) in lparam.
    def press
      window = User32.FindWindowW(CLASS, nil)
      raise "no global-hotkey window" if window.null?

      User32.PostMessageW(window, 0x312, HOTKEY.id, (0x87 << 16) | 0x7) != 0 or raise "PostMessageW failed"
    end

    # Dispatches this thread's queued messages, then waits until the
    # channel holds +count+ events.
    def wait_for(receiver, count)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      loop do
        while User32.PeekMessageW(MESSAGE, nil, 0, 0, 1) != 0 # PM_REMOVE
          User32.TranslateMessage(MESSAGE)
          User32.DispatchMessageW(MESSAGE)
        end
        break if receiver.len >= count
        raise "only \#{receiver.len} of \#{count} events arrived" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        sleep 0.02
      end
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
  RUBY

  private def press_and_release(id)
    [[id, "Pressed"], [id, "Released"]]
  end

  # crossbeam's TryIter is not fused (src/channel.rs:1297-1309): its next
  # calls try_recv again after a None. One TryIter, ended on the empty
  # channel, answers the events global-hotkey's window procedure delivers
  # later. An Enumerator's next would raise StopIteration until rewind, so
  # this fails if TryIter's override of next is removed.
  def test_a_try_iter_that_has_ended_answers_the_events_the_crate_delivers_after
    skip_unless_platform(:windows)

    (id, ended, events, ended_again), = in_child(POSTED + <<~RUBY)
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
    skip_unless_platform(:windows)

    (id, ended, peeked, taken), = in_child(POSTED + <<~RUBY)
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
    skip_unless_platform(:windows)

    (id, ended, peeked, taken), = in_child(POSTED + <<~RUBY)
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

  # A Rust handler that panics, which the handler_panic_on hook installs as
  # global-hotkey's own (src/lib.rs:112-124; the hook exists only in the
  # repository's build), runs inside the crate's window procedure, an
  # `extern "system"` function (windows/mod.rs:161-227). A panic cannot
  # unwind out of it, so the process aborts, for the release that
  # WM_TIMER reports (windows/mod.rs:205-221) as for the press. The child
  # posts the press, which the window procedure sends through the handler,
  # then dispatches the timer's message, and never reaches its answer.
  def test_a_rust_handler_that_panics_on_a_release_aborts_the_process
    skip_unless_platform(:windows)

    error = assert_raises(RuntimeError) do
      in_child(POSTED + <<~RUBY)
        G.const_get(:Native).__send__(:handler_panic_on, :Released)
        press
        wait_for(G::GlobalHotKeyEvent.receiver, 2)
        "survived"
      RUBY
    end

    assert_match(/a handler panicked on Released/, error.message)
    assert_match(/panic in a function that cannot unwind/, error.message)
    refute_match(/survived/, error.message)
  end

  def test_a_rust_handler_that_panics_on_a_press_aborts_the_process
    skip_unless_platform(:windows)

    error = assert_raises(RuntimeError) do
      in_child(POSTED + <<~RUBY)
        G.const_get(:Native).__send__(:handler_panic_on, :Pressed)
        press
        wait_for(G::GlobalHotKeyEvent.receiver, 1)
        "survived"
      RUBY
    end

    assert_match(/a handler panicked on Pressed/, error.message)
    assert_match(/panic in a function that cannot unwind/, error.message)
  end
end
