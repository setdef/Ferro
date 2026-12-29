# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension loads once ferro-global_hotkey is loaded and
# fails without it: the system's loader gives it the copy of global-hotkey
# that ferro-global_hotkey put in the process, and it calls global-hotkey's
# code there, so the process has one event handler
# (gems/global_hotkey/docs/contributors/design.md, "A gem that uses
# ferro-global_hotkey"). test/desktop/test_manager_sharing.rb shares a
# manager, and test/slow/test_linux_event_sharing.rb the channel.
class TestSharing < Minitest::Test
  include HotkeySuite

  private def with_dependent(script)
    in_child("require #{DependentExtension.path.dump}\n#{script}").first
  end

  def test_the_extension_runs_on_global_hotkey_once_ferro_global_hotkey_is_loaded
    assert_equal "shift+alt+KeyQ", with_dependent(%(FerroGlobalHotkeyDependent.written("Alt+Shift+Q")))
  end

  # ferro-magnus puts every library but global-hotkey's in the process.
  def test_the_extension_without_ferro_global_hotkey_finds_no_global_hotkey
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    _, errors, status = Open3.capture3(UNBUNDLED.merge("PATH" => HotkeySuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/magnus"\nrequire #{DependentExtension.path.dump}))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-global_hotkey's.
  def test_the_extension_imports_the_library_ferro_global_hotkey_carries
    assert_includes File.binread(DependentExtension.path), HotkeySuite.dylib
  end

  # global-hotkey keeps the first handler set and ignores the rest
  # (src/lib.rs:112-124), whichever gem set it.
  def test_global_hotkey_ignores_the_extensions_handler_once_ruby_set_one
    first, second = with_dependent(<<~RUBY)
      Ferro::GlobalHotkey::GlobalHotKeyEvent.set_event_handler { |_| }
      [FerroGlobalHotkeyDependent.handle, FerroGlobalHotkeyDependent.handled]
    RUBY

    refute first, "global-hotkey kept a second handler"
    assert_equal 0, second
  end

  # The thread that calls Ruby's handler starts only for a handler
  # global-hotkey kept, so none waits for events that never come.
  def test_global_hotkey_ignores_rubys_handler_once_the_extension_set_one
    kept, thread = with_dependent(<<~RUBY)
      kept = FerroGlobalHotkeyDependent.handle
      event = Ferro::GlobalHotkey::GlobalHotKeyEvent
      event.set_event_handler { |_| }
      [kept, event.instance_variable_get(:@handler_thread).inspect]
    RUBY

    assert kept, "global-hotkey ignored the first handler"
    assert_equal "nil", thread
  end

  PRELUDE = <<~RUBY
    G = Ferro::GlobalHotkey
    H = G::Hotkey
    D = FerroGlobalHotkeyDependent
    Warning[:deprecated] = false
    # Whether each of +values+ comes back from the extension's +method+ with
    # the text global-hotkey writes for it, and as an equal value of its
    # class.
    def crosses?(values, method)
      values.all? do |value|
        text, back = D.public_send(method, value)
        text == value.debug && back.debug == text && back == value && back.class == value.class
      end
    end
  RUBY

  # The hotkey's `debug` has its four fields, where its `==` leaves
  # `repeat` out.
  def test_a_hotkey_crosses_with_every_field_and_comes_back
    crossed = with_dependent(PRELUDE + <<~RUBY)
      mods = H::Modifiers::SHIFT | H::Modifiers::SUPER
      crosses?([
        H::HotKey.new(mods, H::Code::KeyR),
        H::HotKey.new_with_repeat(nil, H::Code::F19, true),
        H::HotKey.new(mods, H::Code::KeyR, true, 4_294_967_295),
        H::HotKey.new(mods, H::Code::KeyR, false, 0),
      ], :cross_hotkey)
    RUBY

    assert crossed
  end

  def test_ruby_takes_a_hotkey_the_extension_made_with_every_field
    text, written, fields = with_dependent(PRELUDE + <<~RUBY)
      hotkey = D.hotkey
      [hotkey.debug, hotkey.to_s, [hotkey.mods.bits, hotkey.key.to_s, hotkey.repeat, hotkey.id]]
    RUBY

    assert_equal "HotKey { mods: Modifiers(SHIFT | 0x100000), key: KeyD, repeat: true, id: 7 }", text
    assert_equal "shift+KeyD", written
    assert_equal [0x100200, "KeyD", true, 7], fields
  end

  def test_every_code_flag_and_state_crosses_and_comes_back
    codes, flags, states = with_dependent(PRELUDE + <<~RUBY)
      codes = H::Code.constants.map { |name| H::Code.const_get(name) }.grep(H::Code)
      flags = [0, 0xFFFF_FFFF, *32.times.map { |bit| 1 << bit }].map { |bits| H::Modifiers.from_bits_retain(bits) }
      states = [G::HotKeyState::Pressed, G::HotKeyState::Released]
      [
        codes.size == 216 && crosses?(codes, :cross_code), crosses?(flags, :cross_modifiers),
        crosses?(states, :cross_state)
      ]
    RUBY

    assert codes, "a Code changed as it crossed"
    assert flags, "a Modifiers changed as it crossed"
    assert states, "a HotKeyState changed as it crossed"
  end

  def test_an_event_crosses_with_every_field_and_comes_back
    crossed = with_dependent(PRELUDE + <<~RUBY)
      crosses?([
        G::GlobalHotKeyEvent.new(id: 0, state: G::HotKeyState::Pressed),
        G::GlobalHotKeyEvent.new(id: 4_294_967_295, state: G::HotKeyState::Released),
      ], :cross_event)
    RUBY

    assert crossed
  end

  # An exception's field is all the crate's error has, and its class builds
  # the same message from it.
  def test_every_error_crosses_with_its_field_and_comes_back
    errors, parse_errors = with_dependent(PRELUDE + <<~RUBY)
      hotkey = H::HotKey.new(H::Modifiers::ALT, H::Code::KeyR, true, 7)
      parse_errors = H::HotKeyParseError.constants.map { |name| H::HotKeyParseError.const_get(name).new("a++b") }
      errors = [
        G::Error::OsError.new(Errno::EACCES.new), G::Error::OsError.new(IOError.new("custom")),
        *parse_errors.map { |error| G::Error::HotKeyParseError.new(error) },
        G::Error::FailedToRegister.new("F24"), G::Error::FailedToUnRegister.new(hotkey),
        G::Error::AlreadyRegistered.new(hotkey), G::Error::FailedToWatchMediaKeyEvent.new,
      ]
      [
        errors.size == 9 && crosses?(errors, :cross_error),
        parse_errors.size == 3 && crosses?(parse_errors, :cross_parse_error),
      ]
    RUBY

    assert errors, "an Error changed as it crossed"
    assert parse_errors, "a HotKeyParseError changed as it crossed"
  end

  # An error of the crate's that another extension raises is the exception
  # ferro-global_hotkey raises for it.
  def test_the_extension_raises_the_crates_error_as_the_gems_exception
    raised = with_dependent(<<~RUBY)
      begin
        FerroGlobalHotkeyDependent.written("Alt+")
      rescue Ferro::GlobalHotkey::Hotkey::HotKeyParseError::EmptyToken => e
        e.to_a
      end
    RUBY

    assert_equal ["Alt+"], raised
  end

  # The classes the variants share stand for no error of the crate's.
  def test_an_error_that_is_no_variant_is_refused
    messages = with_dependent(PRELUDE + <<~RUBY)
      { cross_error: G::Error.new("x"), cross_parse_error: H::HotKeyParseError.new("x") }.map do |method, error|
        D.public_send(method, error)
      rescue TypeError => e
        e.message
      end
    RUBY

    expected = %w[Error Hotkey::HotKeyParseError]
      .map { |name| "Ferro::GlobalHotkey::#{name} is no variant of global-hotkey's errors" }
    assert_equal expected, messages
  end

  # An instance of a subclass stands for the crate's value its class does.
  def test_an_instance_of_a_subclass_crosses_as_its_class_does
    texts = with_dependent(PRELUDE + <<~RUBY)
      [
        D.cross_hotkey(Class.new(H::HotKey).from_str("shift+KeyD")).first,
        D.cross_state(Class.new(G::HotKeyState).__send__(:new, :Pressed, 0)).first,
      ]
    RUBY

    assert_equal ["HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }", "Pressed"], texts
  end

  def test_an_object_of_another_class_is_refused_as_a_wrong_argument
    messages = with_dependent(PRELUDE + <<~RUBY)
      %i[cross_hotkey cross_modifiers cross_code cross_state cross_event].map do |method|
        D.public_send(method, nil)
      rescue TypeError => e
        e.message
      end
    RUBY

    expected = %w[Hotkey::HotKey Hotkey::Modifiers Hotkey::Code HotKeyState GlobalHotKeyEvent]
      .map { |name| "wrong argument type NilClass (expected Ferro::GlobalHotkey::#{name})" }
    assert_equal expected, messages
  end
end
