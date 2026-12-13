# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

# Registering real hotkeys with the real system. Each hotkey is one nobody
# uses, and each test unregisters what it registered. On Linux the
# manager grabs keys on the suite's private X server.
class TestManager < Minitest::Test
  include HotkeySuite
  include RegisteringTests

  Error = GlobalHotkey::Error
  Code = Hotkey::Code

  def setup
    require_x_server if PLATFORM == :linux
    super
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
  # (CarbonEventsCore.h), which 0.11.0 reports so (macos/mod.rs:138-140),
  # as Windows and Linux do (windows/mod.rs:105-115, x11/mod.rs:173-186).
  def test_a_second_registration_is_refused
    hotkey = unusual
    register(hotkey)

    error = assert_raises(Error::AlreadyRegistered) { @manager.register(hotkey) }
    assert_equal [hotkey], error.to_a
    assert_match(/\AHotKey already registered: HotKey \{ mods: Modifiers\(/, error.message)
  end

  # A key the platform has no code for. macOS has none for F24
  # (macos/mod.rs:510-626); Windows none for Fn (windows/mod.rs:268-413);
  # global-hotkey's X11 keysym table none for Fn (x11/mod.rs:332-498).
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
  # to remove; Windows' UnregisterHotKey fails (windows/mod.rs:129-145).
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
end
