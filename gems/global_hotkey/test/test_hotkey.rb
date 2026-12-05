# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: Apache-2.0 OR MIT
# SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
# SPDX-SnippetComment: test_parse_hotkey, test_equality, and the module
#   doc's examples ported from global-hotkey 0.11.0 src/hotkey.rs:11-27,
#   460-577
#++

# HotKey's construction, parsing, and text, through global-hotkey.
class TestHotKey < Minitest::Test
  include HotkeySuite

  Mods = Hotkey::Modifiers
  Code = Hotkey::Code
  HotKey = Hotkey::HotKey

  private def assert_parses(text, mods, key)
    parsed = HotKey.from_str(text)

    assert_equal [mods, key], [parsed.mods, parsed.key], text
  end

  # global-hotkey's test_parse_hotkey (src/hotkey.rs:492-599).
  def test_global_hotkeys_parse_cases
    assert_parses "KeyX", Mods.empty, Code::KeyX
    assert_parses "CTRL+KeyX", Mods::CONTROL, Code::KeyX
    assert_parses "SHIFT+KeyC", Mods::SHIFT, Code::KeyC
    assert_parses "meta+ctrl+SHIFT+alt+ArrowUp", Mods::META | Mods::CONTROL | Mods::SHIFT | Mods::ALT, Code::ArrowUp
    assert_parses "Digit5", Mods.empty, Code::Digit5
    assert_parses "KeyG", Mods.empty, Code::KeyG
    assert_parses "SHiFT+F12", Mods::SHIFT, Code::F12
    assert_parses "CmdOrCtrl+Space", ((PLATFORM == :macos) ? Mods::META : Mods::CONTROL), Code::Space

    # Just modifiers is not a hotkey, and must not panic.
    assert_raises(Hotkey::HotKeyParseError::InvalidFormat) { HotKey.from_str("Shift+Ctrl") }
  end

  # global-hotkey's test_equality (src/hotkey.rs:601-636).
  def test_equal_hotkeys_have_equal_ids
    h1 = HotKey.from_str("Shift+KeyR")
    h2 = HotKey.from_str("Shift+KeyR")
    h3 = HotKey.new(Mods::SHIFT, Code::KeyR)
    h4 = HotKey.from_str("Alt+KeyR")
    h5 = HotKey.from_str("Alt+KeyR")
    h6 = HotKey.from_str("KeyR")

    assert(h1 == h2 && h2 == h3 && h3 != h4 && h4 == h5 && h5 != h6)
    assert(h1.id == h2.id && h2.id == h3.id && h3.id != h4.id && h4.id == h5.id && h5.id != h6.id)
  end

  # The module doc: modifiers come before the key (src/hotkey.rs:18-27).
  def test_modifiers_must_come_before_the_key
    assert_equal "shift+alt+KeyQ", HotKey.from_str("shift+alt+KeyQ").to_s
    error = assert_raises(Hotkey::HotKeyParseError::InvalidFormat) { HotKey.from_str("shift+KeyQ+alt") }
    assert_equal 'Invalid hotkey format: "shift+KeyQ+alt", an hotkey should have the modifiers first and only ' \
      'one main key, for example: "Shift + Alt + K"', error.message
  end

  def test_new_computes_global_hotkeys_id
    assert_equal (0x200 << 16) | 22, HotKey.new(Mods::SHIFT, Code::KeyD).id
    assert_equal 22, HotKey.new(nil, Code::KeyD).id
    assert_equal Mods.empty, HotKey.new(nil, Code::KeyD).mods
    assert_equal (0x8 << 16) | 62, HotKey.new(Mods::CONTROL, Code::Space).id
  end

  # HotKey has a public field `id` and a method `HotKey::id(&self)` that
  # both take no argument (src/hotkey.rs:60-61, :103-107). The field keeps
  # the name on the instance, and the method is the class method that takes
  # the receiver, as Rust's `HotKey::id(&hotkey)` spells it
  # (docs/contributors/design/translation.md, the field-and-method row).
  def test_the_method_id_is_a_class_method_that_takes_the_hotkey
    computed = HotKey.new(Mods::SHIFT, Code::KeyD)
    literal = HotKey.new(Mods::SHIFT, Code::KeyD, false, 7)

    assert_equal computed.id, HotKey.id(computed)
    assert_equal 7, HotKey.id(literal)
    assert_equal 0, HotKey.id(HotKey.new(nil, Code::Backquote))
  end

  def test_the_class_method_id_refuses_what_is_no_hotkey
    [nil, 7, "shift+KeyD", Mods::SHIFT].each do |value|
      error = assert_raises(TypeError, value.inspect) { HotKey.id(value) }
      assert_equal "wrong argument type #{value.class} (expected #{HotKey})", error.message
    end
    assert_raises(ArgumentError) { HotKey.id }
  end

  def test_new_turns_super_into_meta
    super_d = quietly { HotKey.new(Mods::SUPER | Mods::SHIFT, Code::KeyD) }

    assert_equal Mods::META | Mods::SHIFT, super_d.mods
    assert_equal HotKey.new(Mods::META | Mods::SHIFT, Code::KeyD), super_d
  end

  def test_an_id_makes_the_rust_struct_literal
    literal = HotKey.new(mods: quietly { Mods::SUPER }, key: Code::KeyD, id: 7)

    assert_equal [quietly { Mods::SUPER }, 7], [literal.mods, literal.id]
    assert_equal 7, HotKey.new(Mods::ALT, Code::F19, false, 7).id
    assert_equal 9, literal.with(id: 9).id
    assert_equal HotKey.new(Mods::ALT, Code::KeyQ), HotKey.new(mods: Mods::ALT, key: Code::KeyQ)
  end

  # The literal path checks its fields as the constructor does: a Rust
  # literal with the wrong types would not compile
  # (gems/global_hotkey/docs/contributors/design.md, "HotKey").
  def test_the_literal_checks_its_fields
    assert_raises(TypeError) { HotKey.new(mods: "junk", key: Code::KeyA, id: 3) }
    assert_raises(TypeError) { HotKey.new(mods: nil, key: Code::KeyA, id: 3) }
    assert_raises(TypeError) { HotKey.new(mods: Mods::ALT, key: 2, id: 3) }
    assert_raises(RangeError) { HotKey.new(mods: Mods::ALT, key: Code::KeyA, id: 1 << 32) }
    assert_raises(TypeError) { HotKey.new(Mods::ALT, Code::KeyA, false, "3") }
  end

  # A Rust literal takes no number of another type, so an id that is not an
  # Integer raises, a Float cut to an Integer and a Rational included.
  def test_an_id_that_is_not_an_integer_raises_a_type_error
    [1.5, 3.0, Rational(3), "3", false, true, :three].each do |id|
      error = assert_raises(TypeError, "id #{id.inspect}") { HotKey.new(Mods::SHIFT, Code::KeyQ, false, id) }
      assert_match(/\Ano implicit conversion of .+ into Integer\z/, error.message)
      assert_raises(TypeError) { HotKey.new(mods: Mods::SHIFT, key: Code::KeyQ, id:) }
      assert_raises(TypeError) { HotKey.new(Mods::SHIFT, Code::KeyQ).with(id:) }
    end
    assert_equal "no implicit conversion of false into Integer",
      assert_raises(TypeError) { HotKey.new(Mods::SHIFT, Code::KeyQ, false, false) }.message
  end

  # with is Rust's struct update syntax, `HotKey { id: 3, ..hotkey }`,
  # which the compiler type-checks, so it checks its fields as the literal
  # does and raises where the wrong one is given, not at the next call that
  # reaches global-hotkey.
  def test_with_checks_its_fields
    hotkey = HotKey.new(Mods::ALT, Code::KeyQ)

    assert_raises(TypeError) { hotkey.with(mods: "junk") }
    assert_raises(TypeError) { hotkey.with(mods: nil) }
    assert_raises(TypeError) { hotkey.with(key: 2) }
    assert_raises(TypeError) { hotkey.with(id: "3") }
    assert_raises(RangeError) { hotkey.with(id: 1 << 32) }
    assert_raises(RangeError) { hotkey.with(id: -1) }
  end

  def test_with_answers_a_checked_copy_that_keeps_the_other_fields
    hotkey = HotKey.new(Mods::ALT, Code::KeyQ)
    changed = hotkey.with(id: 3, key: Code::KeyW)

    assert_equal [Mods::ALT, Code::KeyW, 3], [changed.mods, changed.key, changed.id]
    assert_predicate changed, :frozen?
    assert_same hotkey, hotkey.with
    assert_equal Mods::SHIFT, hotkey.with(mods: Mods::SHIFT).mods
    assert_raises(ArgumentError) { hotkey.with(name: 1) }
    assert_raises(ArgumentError) { hotkey.with(Mods::SHIFT) }
  end

  def test_a_positional_field_and_keywords_together_raise
    assert_raises(ArgumentError) { HotKey.new(Mods::SHIFT, mods: Mods::ALT, key: Code::KeyA) }
    assert_raises(ArgumentError) { HotKey.new(nil, Code::KeyA, key: Code::KeyB) }
  end

  # global-hotkey's `new` takes two arguments (src/hotkey.rs:121): a call
  # with fewer, and no keywords, is a wrong count of arguments.
  def test_fewer_than_two_positional_arguments_and_no_keywords_raise_argument_error
    [[], [Mods::SHIFT], [nil]].each do |arguments|
      error = assert_raises(ArgumentError, arguments.inspect) { HotKey.new(*arguments) }

      assert_equal "wrong number of arguments (given #{arguments.size}, expected 2..4)", error.message
    end
  end

  def test_two_positional_arguments_of_the_wrong_type_still_raise_type_error
    assert_raises(TypeError) { HotKey.new(nil, nil) }
    assert_raises(TypeError) { HotKey.new(Mods::SHIFT, nil) }
    assert_raises(TypeError) { HotKey.new(mods: nil, key: nil) }
    assert_raises(TypeError) { HotKey.new(mods: Mods::SHIFT) }
  end

  def test_five_positional_arguments_and_an_unknown_keyword_raise_argument_error
    assert_raises(ArgumentError) { HotKey.new(Mods::SHIFT, Code::KeyQ, false, 1, 2) }
    assert_raises(ArgumentError) { HotKey.new(mods: Mods::SHIFT, key: Code::KeyQ, name: 1) }
  end

  def test_a_hotkey_survives_marshal
    hotkey = HotKey.from_str("ctrl+alt+F19")
    copy = Marshal.load(Marshal.dump(hotkey))

    assert_equal hotkey, copy
    assert copy.eql?(hotkey)
    assert_equal hotkey.hash, copy.hash
    assert_same Code::F19, copy.key
  end

  def test_a_hotkey_is_a_frozen_shareable_value
    hotkey = HotKey.from_str("alt+F19")

    assert_predicate hotkey, :frozen?
    assert Ractor.shareable?(Ractor.make_shareable(hotkey))
    assert_equal({ hotkey => 1 }, { HotKey.from_str("Alt+F19") => 1 })
  end

  def test_wrong_types_raise_type_error
    assert_raises(TypeError) { HotKey.new(:shift, Code::KeyQ) }
    assert_raises(TypeError) { HotKey.new(Mods::SHIFT, "KeyQ") }
    assert_raises(ArgumentError) { HotKey.new(Mods::SHIFT, Code::KeyQ, mods: Mods::ALT) }
    assert_raises(TypeError) { HotKey.from_str(:KeyQ) }
  end

  def test_each_parse_error_has_global_hotkeys_message
    unsupported = assert_raises(Hotkey::HotKeyParseError::UnsupportedKey) { HotKey.from_str("Shift+Nope") }
    assert_equal "Couldn't recognize \"Nope\" as a valid key for hotkey, if you feel like it should be, please " \
      "report this to https://github.com/tauri-apps/muda", unsupported.message

    empty = assert_raises(Hotkey::HotKeyParseError::EmptyToken) { HotKey.from_str("Shift++KeyA") }
    assert_equal "Found empty token while parsing hotkey: Shift++KeyA", empty.message

    assert_raises(Hotkey::HotKeyParseError::UnsupportedKey) { HotKey.from_str("") }
    assert_kind_of StandardError, unsupported
    refute_kind_of GlobalHotkey::Error, unsupported
  end

  # Each variant carries the String global-hotkey built it with
  # (src/hotkey.rs:219, :197, :231), by position, and its Debug text.
  def test_each_parse_error_carries_the_part_global_hotkey_names
    unsupported = assert_raises(Hotkey::HotKeyParseError::UnsupportedKey) { HotKey.from_str("Shift+Nope") }
    empty = assert_raises(Hotkey::HotKeyParseError::EmptyToken) { HotKey.from_str("Shift++KeyA") }
    invalid = assert_raises(Hotkey::HotKeyParseError::InvalidFormat) { HotKey.from_str("Shift+Ctrl") }

    assert_equal ["Nope"], unsupported.to_a
    assert_equal ["Shift++KeyA"], empty.deconstruct
    assert_equal ["Shift+Ctrl"], invalid.to_a
    assert_equal 'UnsupportedKey("Nope")', unsupported.debug
    assert_equal 'InvalidFormat("Shift+Ctrl")', invalid.debug
  end

  def test_debug_is_global_hotkeys_derived_debug
    hotkey = HotKey.from_str("shift+KeyQ")

    assert_equal "HotKey { mods: Modifiers(SHIFT), key: KeyQ, repeat: false, id: #{hotkey.id} }", hotkey.debug
    assert_equal "HotKey { mods: Modifiers(0x0), key: F19, repeat: false, id: 1 }",
      HotKey.new(mods: Hotkey::Modifiers.empty, key: Hotkey::Code::F19, id: 1).debug
    assert_match(/\A#<data Ferro::GlobalHotkey::Hotkey::HotKey mods=/, hotkey.inspect)
  end

  # global-hotkey's repeat_does_not_affect_identity (src/hotkey.rs:620-636),
  # with a Set for its HashSet: the second insert finds the first hotkey, so
  # the set keeps the repeating one.
  def test_repeat_does_not_affect_identity
    hotkey = HotKey.new(Mods::SHIFT, Code::KeyR)
    repeating = HotKey.new_with_repeat(Mods::SHIFT, Code::KeyR, true)

    refute hotkey.repeat
    assert repeating.repeat
    assert_equal hotkey, repeating
    assert_equal hotkey.id, repeating.id

    hotkeys = Set.new
    assert hotkeys.add?(repeating)
    refute hotkeys.add?(hotkey)
    assert hotkeys.to_a.first.repeat
    assert hotkeys.delete?(hotkey)
  end

  def test_eql_and_hash_ignore_repeat_and_keep_the_other_fields
    hotkey = HotKey.new(Mods::SHIFT, Code::KeyR)
    repeating = HotKey.new_with_repeat(Mods::SHIFT, Code::KeyR, true)

    assert hotkey.eql?(repeating)
    assert_equal hotkey.hash, repeating.hash
    assert_equal({ hotkey => 1 }, { repeating => 1 })
    refute_equal hotkey, HotKey.new(Mods::ALT, Code::KeyR)
    refute_equal hotkey, HotKey.new(Mods::SHIFT, Code::KeyT)
    refute_equal hotkey, hotkey.with(id: 3)
    refute hotkey.eql?(hotkey.with(id: 3))
    refute_equal hotkey, hotkey.to_s
  end

  def test_a_hotkey_equals_only_a_hotkey_of_its_own_class
    subclass = Class.new(HotKey)

    refute_equal HotKey.new(Mods::SHIFT, Code::KeyR), subclass.new(Mods::SHIFT, Code::KeyR)
    assert_equal subclass.new_with_repeat(Mods::SHIFT, Code::KeyR, true), subclass.new(Mods::SHIFT, Code::KeyR)
  end

  def test_new_with_repeat_keeps_repeat_and_computes_the_id_as_new_does
    repeating = HotKey.new_with_repeat(Mods::SHIFT, Code::KeyR, true)

    assert_equal HotKey.new(Mods::SHIFT, Code::KeyR).id, repeating.id
    assert_equal [Mods::SHIFT, Code::KeyR, true], [repeating.mods, repeating.key, repeating.repeat]
    refute HotKey.new_with_repeat(nil, Code::KeyR, false).repeat
    assert_predicate repeating, :frozen?
    assert_equal Mods::META | Mods::SHIFT, quietly { HotKey.new_with_repeat(Mods::SUPER | Mods::SHIFT, Code::KeyD, true).mods }
    assert_equal Mods.empty, HotKey.new_with_repeat(nil, Code::F19, true).mods
  end

  def test_new_takes_repeat_by_position_and_by_keyword
    assert HotKey.new(Mods::ALT, Code::F19, true).repeat
    assert HotKey.new(mods: Mods::ALT, key: Code::F19, repeat: true).repeat
    refute HotKey.new(mods: Mods::ALT, key: Code::F19).repeat
    assert_equal HotKey.new(Mods::ALT, Code::F19).id, HotKey.new(Mods::ALT, Code::F19, true).id

    literal = HotKey.new(Mods::ALT, Code::F19, true, 7)
    assert_equal [true, 7], [literal.repeat, literal.id]
    assert_equal [false, 7], HotKey.new(mods: Mods::ALT, key: Code::F19, id: 7).then { |hotkey| [hotkey.repeat, hotkey.id] }
    assert_equal [true, 7], HotKey.new(mods: Mods::ALT, key: Code::F19, repeat: true, id: 7).then { |hotkey| [hotkey.repeat, hotkey.id] }
  end

  def test_repeat_must_be_true_or_false
    [nil, 1, "true", :true].each do |repeat|
      error = assert_raises(TypeError, repeat.inspect) { HotKey.new(Mods::ALT, Code::F19, repeat) }
      assert_equal "wrong argument type #{repeat.class} (expected true or false)", error.message
      assert_raises(TypeError) { HotKey.new(mods: Mods::ALT, key: Code::F19, repeat:) }
      assert_raises(TypeError) { HotKey.new_with_repeat(Mods::ALT, Code::F19, repeat) }
      assert_raises(TypeError) { HotKey.new(Mods::ALT, Code::F19).with(repeat:) }
    end
  end

  def test_new_with_repeat_checks_its_arguments_as_new_does
    assert_raises(TypeError) { HotKey.new_with_repeat(:shift, Code::KeyQ, true) }
    assert_raises(TypeError) { HotKey.new_with_repeat(Mods::SHIFT, "KeyQ", true) }
    assert_raises(ArgumentError) { HotKey.new_with_repeat(Mods::SHIFT, Code::KeyQ) }
  end

  def test_with_changes_repeat_and_keeps_the_rest
    hotkey = HotKey.new(Mods::ALT, Code::KeyQ)
    repeating = hotkey.with(repeat: true)

    assert repeating.repeat
    assert_equal [hotkey.mods, hotkey.key, hotkey.id], [repeating.mods, repeating.key, repeating.id]
    assert_predicate repeating, :frozen?
    refute repeating.with(repeat: false).repeat
  end

  def test_the_parts_round_trip_with_repeat
    repeating = HotKey.new_with_repeat(Mods::ALT | Mods::SHIFT, Code::F19, true)
    parts = GlobalHotkey.__send__(:parts, repeating)

    assert_equal [repeating.mods.bits, "F19", true, repeating.id], parts
    rebuilt = HotKey.__send__(:from_parts, parts)
    assert rebuilt.repeat
    assert_equal repeating.debug, rebuilt.debug
  end

  def test_a_hotkey_parsed_from_text_does_not_repeat
    refute HotKey.from_str("shift+KeyR").repeat
  end

  def test_debug_shows_repeat_as_the_derived_debug_does
    repeating = HotKey.new_with_repeat(Mods::SHIFT, Code::KeyQ, true)

    assert_equal "HotKey { mods: Modifiers(SHIFT), key: KeyQ, repeat: true, id: #{repeating.id} }", repeating.debug
    assert_equal %i[mods key repeat id], repeating.to_h.keys
    assert_match(/, repeat=true, /, repeating.inspect)
  end

  def test_repeat_leaves_the_text_and_matches_alone
    repeating = HotKey.new_with_repeat(Mods::SHIFT, Code::KeyQ, true)

    assert_equal "shift+KeyQ", repeating.to_s
    assert repeating.matches(Mods::SHIFT, Code::KeyQ)
  end

  def test_a_repeating_hotkey_survives_marshal
    repeating = HotKey.new_with_repeat(Mods::SHIFT, Code::KeyQ, true)
    copy = Marshal.load(Marshal.dump(repeating))

    assert copy.repeat
    assert_equal repeating.debug, copy.debug
  end

  def test_try_from_is_from_str
    assert_equal HotKey.from_str("ctrl+F19"), HotKey.try_from("ctrl+F19")
    assert_raises(Hotkey::HotKeyParseError::InvalidFormat) { HotKey.try_from("F19+ctrl") }
  end

  def test_text_lists_modifiers_in_global_hotkeys_order
    hotkey = HotKey.from_str("Meta+Alt+Control+Shift+F19")

    assert_equal "shift+control+alt+meta+F19", hotkey.into_string
    assert_equal hotkey.into_string, hotkey.to_s
    assert_equal hotkey, HotKey.from_str(hotkey.to_s)
  end

  def test_single_characters_and_aliases_parse_as_global_hotkey_maps_them
    assert_equal Code::KeyA, HotKey.from_str("a").key
    assert_equal Code::Digit5, HotKey.from_str("5").key
    assert_equal Code::Escape, HotKey.from_str("ctrl+Esc").key
    assert_equal Code::ArrowUp, HotKey.from_str("alt+up").key
    assert_equal Code::NumpadAdd, HotKey.from_str("NumPlus").key
    assert_equal quietly { Code::Super }, HotKey.from_str("Super").key
  end

  def test_matches_counts_only_shift_control_alt_and_meta
    shift_q = HotKey.from_str("shift+KeyQ")

    assert shift_q.matches(Mods::SHIFT | Mods::CAPS_LOCK | Mods::NUM_LOCK, Code::KeyQ)
    refute shift_q.matches(Mods::SHIFT | Mods::ALT, Code::KeyQ)
    refute shift_q.matches(Mods::SHIFT, Code::KeyW)
    assert_raises(TypeError) { shift_q.matches(Mods::SHIFT, :KeyQ) }
  end

  def test_cmd_or_ctrl_follows_the_platform
    expected = (PLATFORM == :macos) ? Mods::META : Mods::CONTROL

    assert_equal expected, Hotkey::CMD_OR_CTRL
  end
end

#--
# SPDX-SnippetEnd
#++
