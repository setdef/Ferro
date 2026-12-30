# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# tao's keyboard values (tao 0.38.0 src/keyboard.rs) and RawKeyEvent
# (src/event.rs:772-784).
class TestKeyboard < Minitest::Test
  include TaoSuite

  KeyCode = Ferro::Tao::KeyCode
  NativeKeyCode = Ferro::Tao::NativeKeyCode
  RawKeyEvent = Ferro::Tao::RawKeyEvent
  ElementState = Ferro::Tao::ElementState

  # The scancode of the A key on each system, by tao's tables
  # (src/platform_impl/linux/keycode.rs, macos/keycode.rs,
  # windows/keycode.rs), and the NativeKeyCode a scancode tao does not
  # know becomes there.
  SCANCODES = {
    linux: [0x26, NativeKeyCode::Gtk],
    macos: [0x00, NativeKeyCode::MacOS],
    windows: [0x1E, NativeKeyCode::Windows],
  }.freeze

  def test_every_unit_variant_is_a_frozen_constant_with_its_name
    assert_equal "KeyA", KeyCode::KeyA.debug
    assert_equal "KeyA", KeyCode::KeyA.to_s
    assert_equal "F35", KeyCode::F35.debug
    assert_kind_of KeyCode, KeyCode::SuperLeft
    assert_predicate KeyCode::Backquote, :frozen?
    refute KeyCode.const_defined?(:MetaLeft)
  end

  def test_a_key_code_is_copy_and_compares_by_variant
    assert_same KeyCode::KeyA, KeyCode::KeyA.dup
    assert_same KeyCode::KeyA, KeyCode::KeyA.clone
    assert_raises(ArgumentError) { KeyCode::KeyA.clone(freeze: false) }
    assert_equal({ KeyCode::KeyA => :left }, { KeyCode.from_str("a") => :left })
    refute_equal KeyCode::KeyA, KeyCode::KeyB
    refute_equal KeyCode::KeyA, :KeyA
  end

  # tao's FromStr reads short forms without regard to case, and answers
  # Unidentified(Unidentified) for every other string (src/keyboard.rs:672-822).
  def test_from_str_reads_as_tao_does
    assert_same KeyCode::Escape, KeyCode.from_str("esc")
    assert_same KeyCode::KeyA, KeyCode.from_str("A")
    assert_same KeyCode::Numpad0, KeyCode.from_str("num0")
    unknown = KeyCode.from_str("KeyA")
    assert_equal KeyCode::Unidentified.new(NativeKeyCode::Unidentified), unknown
    assert_equal "Unidentified(Unidentified)", unknown.debug
    assert_raises(TypeError) { KeyCode.from_str(:esc) }
  end

  # tao's Display quotes "Unidentified" as Debug prints a &str
  # (src/keyboard.rs:824-831); ext/ferro_tao_core/src/keyboard.rs pins the text.
  def test_unidentified_holds_a_native_key_code
    code = KeyCode::Unidentified.new(NativeKeyCode::Gtk.new(248))

    assert_equal "Unidentified(Gtk(248))", code.debug
    assert_equal '"Unidentified"', code.to_s
    assert_equal [NativeKeyCode::Gtk.new(248)], code.deconstruct
    assert_equal code.deconstruct, code.to_a
    assert_equal code, KeyCode::Unidentified.new(NativeKeyCode::Gtk.new(248))
    assert code.eql?(KeyCode::Unidentified.new(NativeKeyCode::Gtk.new(248)))
    assert_equal code.hash, KeyCode::Unidentified.new(NativeKeyCode::Gtk.new(248)).hash
    refute_equal code, KeyCode::Unidentified.new(NativeKeyCode::Windows.new(248))
    assert_same code, code.dup
    assert_predicate code, :frozen?
    assert_raises(TypeError) { KeyCode::Unidentified.new(248) }
  end

  def test_native_key_codes_hold_their_systems_number
    assert_equal "Unidentified", NativeKeyCode::Unidentified.debug
    assert_equal ["Windows(30)", "MacOS(0)", "Gtk(38)", "Android(-1)"],
      [
        NativeKeyCode::Windows.new(30),
        NativeKeyCode::MacOS.new(0),
        NativeKeyCode::Gtk.new(38),
        NativeKeyCode::Android.new(-1),
].map(&:debug)
    case NativeKeyCode::Gtk.new(38)
    in NativeKeyCode::Gtk[code] then assert_equal 38, code
    end
    assert_equal [38], NativeKeyCode::Gtk.new(38).to_a
    refute_equal NativeKeyCode::Gtk.new(38), NativeKeyCode::MacOS.new(38)
    assert_equal({ NativeKeyCode::Gtk.new(1) => 1 }, { NativeKeyCode::Gtk.new(1) => 1 })
    assert_same NativeKeyCode::Unidentified, NativeKeyCode::Unidentified.clone
    assert_raises(ArgumentError) { NativeKeyCode::Unidentified.clone(freeze: false) }
  end

  # magnus converts each number to tao's field type, u16 or i32.
  def test_a_native_key_code_refuses_a_number_its_field_cannot_hold
    assert_raises(RangeError) { NativeKeyCode::Gtk.new(65_536) }
    assert_raises(RangeError) { NativeKeyCode::Windows.new(-1) }
    assert_raises(RangeError) { NativeKeyCode::Android.new(2 ** 31) }
    assert_raises(TypeError) { NativeKeyCode::MacOS.new("0") }
  end

  def test_from_scancode_reads_the_systems_table
    scancode, native = SCANCODES.fetch(PLATFORM)

    assert_same KeyCode::KeyA, KeyCode.from_scancode(scancode)
    assert_equal KeyCode::Unidentified.new(native.new(0xFFFF)), KeyCode.from_scancode(0x1FFFF)
    assert_raises(RangeError) { KeyCode.from_scancode(-1) }
  end

  def test_the_native_layer_refuses_what_it_does_not_give
    assert_raises(ArgumentError) { KeyCode.__send__(:from_native, :Nothing) }
    assert_raises(ArgumentError) { KeyCode.__send__(:from_native, :Unidentified) }
    assert_raises(ArgumentError) { NativeKeyCode.__send__(:from_native, [:Gtk, "1"]) }
    assert_raises(ArgumentError) { Ferro::Tao.const_get(:Native).native_key_code_debug(:Unidentified, 0) }
  end

  def test_a_raw_key_event_is_data_with_taos_debug_text
    event = RawKeyEvent.new(physical_key: KeyCode::KeyA, state: ElementState::Pressed)

    assert_equal "RawKeyEvent { physical_key: KeyA, state: Pressed }", event.debug
    assert_equal event, RawKeyEvent.new(KeyCode::KeyA, ElementState::Pressed)
    assert event.eql?(RawKeyEvent.new(KeyCode::KeyA, ElementState::Pressed))
    assert_same event, event.with
    assert_equal ElementState::Released, event.with(state: ElementState::Released).state
    assert_raises(TypeError) { RawKeyEvent.new(:KeyA, ElementState::Pressed) }
    assert_raises(TypeError) { RawKeyEvent.new(KeyCode::KeyA, :Pressed) }
    assert_raises(TypeError) { event.with(state: :Released) }
  end
end
