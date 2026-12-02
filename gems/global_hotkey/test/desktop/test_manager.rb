# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# Registering real hotkeys with the real system. Each hotkey is one nobody
# uses, and each test unregisters what it registered. On Linux the
# manager grabs keys on the suite's private X server.
class TestManager < Minitest::Test
  include HotkeySuite

  Error = GlobalHotkey::Error
  Code = Hotkey::Code

  # One manager for the suite: on macOS a second cannot exist while the
  # first lives, and Ruby frees a test's manager only when the garbage
  # collector runs.
  def self.manager
    @manager ||= GlobalHotkey::GlobalHotKeyManager.new
  end

  def setup
    require_x_server if PLATFORM == :linux
    @manager = self.class.manager
    @registered = []
  end

  def teardown
    @registered.each do |hotkey|
      @manager.unregister(hotkey)
    rescue Error
      nil
    end
  end

  private def register(hotkey)
    @manager.register(hotkey).tap { @registered << hotkey }
  end

  def test_a_hotkey_registers_and_unregisters
    hotkey = unusual

    assert_nil register(hotkey)
    assert_nil @manager.unregister(hotkey)
    assert_nil register(hotkey), "an unregistered hotkey registers again"
  end

  def test_register_all_and_unregister_all
    keys = [unusual(Code::F19), unusual(Code::F18)]

    assert_nil @manager.register_all(keys)
    @registered.concat(keys)
    assert_nil @manager.unregister_all(keys)
    assert_raises(TypeError) { @manager.register_all(unusual) }
    assert_raises(TypeError) { @manager.register("ctrl+F19") }
  end

  # The same hotkey twice is AlreadyRegistered everywhere: Carbon answers
  # eventHotKeyExistsErr for a hotkey the process holds
  # (CarbonEventsCore.h), which 0.10.0 reports so (macos/mod.rs:129-131),
  # as Windows and Linux do (windows/mod.rs:101-111, x11/mod.rs:173-185).
  def test_a_second_registration_is_refused
    hotkey = unusual
    register(hotkey)

    error = assert_raises(Error::AlreadyRegistered) { @manager.register(hotkey) }
    assert_equal [hotkey], error.to_a
    assert_match(/\AHotKey already registered: HotKey \{ mods: Modifiers\(/, error.message)
  end

  # 0.10.0 maps NumpadEnter and NumpadEqual to their keypad keysyms, and
  # Quote to the apostrophe, where 0.9.0 had none for the first two and
  # leftsinglequotemark for Quote (x11/mod.rs:379, :422-423). The private
  # X server's keymap has the three new keysyms and not the old one.
  def test_linux_registers_the_keypad_enter_and_equal_and_the_quote
    skip_unless_platform(:linux)

    [Code::NumpadEnter, Code::NumpadEqual, Code::Quote].each do |code|
      assert_nil register(unusual(code)), code.to_s
    end
  end

  # A key the platform has no code for. macOS has none for F24
  # (macos/mod.rs:418-534); Windows none for Fn (windows/mod.rs:205-350);
  # global-hotkey's X11 keysym table none for Fn (x11/mod.rs:330-496).
  def test_a_key_the_platform_lacks_fails_to_register
    case PLATFORM
    when :macos
      error = assert_raises(Error::FailedToRegister) { register(unusual(Code::F24)) }
      assert_equal "Unable to register hotkey: Unknown scancode for F24", error.message
    when :windows
      error = assert_raises(Error::FailedToRegister) { register(unusual(Code::Fn)) }
      assert_equal "Unable to register hotkey: Unknown VKCode for Fn", error.message
    else
      error = assert_raises(Error::FailedToRegister) { register(unusual(Code::Fn)) }
      assert_equal "Unable to register hotkey: Unknown scancode for key: Fn", error.message
    end
    # The variant's String, by position (src/error.rs:17-18).
    assert_equal [error.message.delete_prefix("Unable to register hotkey: ")], error.to_a
    assert_equal "FailedToRegister(#{error.to_a.first.dump})", error.debug
  end

  # Unregistering a hotkey nobody registered: macOS and Linux find nothing
  # to remove; Windows' UnregisterHotKey fails (windows/mod.rs:125-131).
  def test_unregistering_an_unknown_hotkey
    hotkey = unusual(Code::F17)

    if PLATFORM == :windows
      error = assert_raises(Error::FailedToUnRegister) { @manager.unregister(hotkey) }
      assert_equal [hotkey], error.to_a
    else
      assert_nil @manager.unregister(hotkey)
    end
  end

  # global-hotkey's manager is not Clone (src/lib.rs:135-137), so no Rust
  # caller can copy one, and a Ruby copy would be a second manager over the
  # same native one. The manager still answers after the refusal; an empty
  # register_all reaches it and grabs no key, which on Linux would stay
  # grabbed until this process's next register.
  def test_a_manager_cannot_be_copied
    copies = [-> { @manager.dup }, -> { @manager.clone }, -> { @manager.clone(freeze: true) }]
    copies.each do |copy|
      error = assert_raises(TypeError, &copy)
      assert_equal "allocator undefined for Ferro::GlobalHotkey::GlobalHotKeyManager", error.message
    end

    assert_nil @manager.register_all([])
  end

  # macOS's manager is Send and Sync (macos/mod.rs:41-42) and not Clone, so
  # a frozen one is shareable and another Ractor gets the object itself.
  # Windows' holds an HWND, a raw pointer (windows/mod.rs:22-24), and so is
  # neither Send nor Sync: Ruby cannot make it shareable, and it crosses
  # to no Ractor, frozen or not (doc/contributors/design/gems/
  # global_hotkey.md, "Ractors"). Linux's is in test/test_linux_manager.rb.
  def test_a_frozen_manager_crosses_to_another_ractor_only_where_the_crate_lets_it
    skip_unless_platform(:macos) unless PLATFORM == :windows

    (unfrozen, outcome), = in_child(<<~RUBY)
      manager = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      unfrozen = begin
        Ractor.new { Ractor.receive }.send(manager)
        "sent"
      rescue TypeError, Ractor::Error
        "refused"
      end
      shared = begin
        Ractor.make_shareable(manager)
        Ractor.new(manager) { |shared| [shared.object_id, Ractor.shareable?(shared)] }.value
          .then { |id, shareable| ["shared", id == manager.object_id, shareable] }
      rescue Ractor::Error => e
        ["unshareable", e.message]
      end
      [unfrozen, shared]
    RUBY

    assert_equal "refused", unfrozen
    if PLATFORM == :windows
      assert_equal "unshareable", outcome.first
      assert_match(/\Acan not make shareable object for #<Ferro::GlobalHotkey::Native::Manager/, outcome.last)
    else
      assert_equal ["shared", true, true], outcome
    end
  end

  # A frozen manager shared between Ractors reaches Carbon from each, and
  # Carbon's RegisterEventHotKey is not thread safe (CarbonEvents.h), so the
  # gem takes one lock in the process around every call that reaches Carbon
  # (doc/contributors/design/gems/global_hotkey.md, "Carbon's lock"). The
  # test build's probe counts the calls inside the lock and the most there
  # were at once; two Ractors that register and unregister together must
  # never be seen in Carbon together. Removing the lock makes the peak 2.
  #
  # The child builds one hotkey before it starts the Ractors. The first
  # instance of a Data subclass makes Ruby 4.1 write the class's member
  # tables onto it, and two Ractors that build their first instances
  # together can read them half written and fail with "corrupted struct"
  # (CI run 46662098195). That race is Ruby's, not this test's subject.
  def test_macos_ractors_sharing_a_manager_call_carbon_one_at_a_time
    skip_unless_platform(:macos)

    (entries, peak, results), = in_child(<<~RUBY)
      g = Ferro::GlobalHotkey
      native = g.const_get(:Native)
      g::Hotkey::HotKey.new(g::Hotkey::Modifiers::ALT, g::Hotkey::Code::F17)
      manager = Ractor.make_shareable(g::GlobalHotKeyManager.new)
      native.__send__(:carbon_probe_reset)
      ractors = [g::Hotkey::Code::F17, g::Hotkey::Code::F18].map do |code|
        Ractor.new(manager, code) do |shared, key|
          Ractor.receive
          mods = Ferro::GlobalHotkey::Hotkey::Modifiers
          hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.new(mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, key)
          Array.new(50) { [shared.register(hotkey), shared.unregister(hotkey)] }.flatten.uniq
        end
      end
      ractors.each { |ractor| ractor.send(:go) }
      results = ractors.map(&:value)
      entries, peak = native.__send__(:carbon_probe)
      [entries, peak, results]
    RUBY

    assert_equal [[nil], [nil]], results, "every call answered"
    assert_equal 200, entries, "the probe saw each call"
    assert_equal 1, peak, "two calls were inside Carbon's lock at once"
  end

  # Carbon refuses to install the same handler twice, so while one manager
  # lives, a second fails to install its own (macos/mod.rs:56-70).
  def test_macos_has_one_manager_at_a_time
    skip_unless_platform(:macos)

    error = assert_raises(Error::OsError) { GlobalHotkey::GlobalHotKeyManager.new }
    assert_match(/\(os error \d+\)\z/, error.message)
    io_error, = error.to_a
    assert_kind_of SystemCallError, io_error
    assert_equal error.message[/\(os error (\d+)\)\z/, 1].to_i, io_error.errno
  end

  # A manager the garbage collector frees runs global-hotkey's Drop, which
  # removes the Carbon handler, so a new manager can install its own. The
  # collector may free it on another thread; then the drop waits for the
  # main thread's next manager call (owned.rs), which the second new is.
  def test_macos_a_freed_manager_makes_room_for_a_new_one
    skip_unless_platform(:macos)

    made, = in_child(<<~RUBY)
      def make
        Ferro::GlobalHotkey::GlobalHotKeyManager.new
        nil
      end

      def make_again
        Ferro::GlobalHotkey::GlobalHotKeyManager.new.class.name
      rescue Ferro::GlobalHotkey::Error::OsError => e
        e.class.name
      end

      make
      3.times { GC.start }
      on_main = make_again
      3.times { GC.start }
      make
      3.times { Thread.new { GC.start }.join }
      [on_main, make_again]
    RUBY
    assert_equal ["Ferro::GlobalHotkey::GlobalHotKeyManager"] * 2, made
  end

  # A freed manager's Drop ends its X11 thread and closes its connection,
  # which releases its grabs, so another manager can grab the same keys.
  # The hotkey is one no test in this process grabs: an unregister here
  # may not have reached the X server yet (the next test).
  def test_linux_a_freed_managers_grab_is_released
    skip_unless_platform(:linux)

    registered, = in_child(<<~RUBY, XServer.env)
      HOTKEY = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F24")
      def grab
        Ferro::GlobalHotkey::GlobalHotKeyManager.new.register(HOTKEY)
        nil
      end
      grab
      other = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      # Ruby's collector scans the stack conservatively, so the first
      # manager may outlive one GC; try again until a deadline.
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      begin
        GC.start
        sleep 0.2
        other.register(HOTKEY).inspect.tap { other.unregister(HOTKEY) }
      rescue Ferro::GlobalHotkey::Error::AlreadyRegistered => e
        retry if Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        e.class.name
      end
    RUBY
    assert_equal "nil", registered
  end

  # global-hotkey's X11 unregister sends its ungrabs without waiting for
  # an answer (x11/mod.rs:210-214), and x11rb sends a request only when a
  # later one waits for its reply, so the X server releases the keys only
  # at that manager's next register. Until then another client cannot grab
  # them.
  def test_linux_an_unregister_reaches_the_x_server_with_the_next_register
    skip_unless_platform(:linux)

    attempts, = in_child(<<~RUBY, XServer.env)
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F24")
      first = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      second = Ferro::GlobalHotkey::GlobalHotKeyManager.new
      first.register(hotkey)
      first.unregister(hotkey)
      sleep 0.5
      attempt = lambda do
        second.register(hotkey).inspect.tap { second.unregister(hotkey) }
      rescue Ferro::GlobalHotkey::Error::AlreadyRegistered => e
        e.class.name
      end
      before = attempt.call
      # Any register flushes; this one grabs keys no test in the parent
      # process grabs, whose own unflushed ungrabs could still hold them.
      first.register(Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+shift+F18"))
      [before, attempt.call]
    RUBY
    assert_equal ["Ferro::GlobalHotkey::Error::AlreadyRegistered", "nil"], attempts
  end

  # Another X client's grab of the same keys is X's BadAccess, which
  # global-hotkey reports as AlreadyRegistered (x11/mod.rs:153-169).
  def test_linux_another_managers_grab_is_already_registered
    skip_unless_platform(:linux)
    hotkey = unusual
    register(hotkey)
    other = GlobalHotkey::GlobalHotKeyManager.new

    error = assert_raises(Error::AlreadyRegistered) { other.register(hotkey) }
    assert_equal [hotkey], error.to_a
  end

  # Without an X server global-hotkey's thread stops at once, and every
  # call returns as if it had worked (x11/mod.rs:31-53, 227-231).
  def test_linux_without_an_x_server_registering_returns
    skip_unless_platform(:linux)

    value, = in_child(<<~RUBY, "DISPLAY" => ":9999", "WAYLAND_DISPLAY" => nil)
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("ctrl+alt+shift+super+F19")
      Ferro::GlobalHotkey::GlobalHotKeyManager.new.register(hotkey).inspect
    RUBY
    assert_equal "nil", value
  end
end
