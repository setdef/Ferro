# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rfd's enums: unit variants are frozen constants, tuple variants are
# classes whose fields are positional, Default is .default
# (docs/contributors/design/gems/rfd.md, "Enums").
class TestEnums < Minitest::Test
  include RfdSuite

  def test_the_private_value_class_of_each_enum_module_is_not_reachable
    assert_raises(NameError) { Ferro::Rfd::MessageButtons::Value }
    assert_raises(NameError) { Ferro::Rfd::MessageDialogResult::Value }
  end

  def test_the_unit_variants_are_frozen_constants_named_for_rfds
    {
      Ferro::Rfd::MessageLevel => %i[Info Warning Error],
      Ferro::Rfd::MessageButtons => %i[Ok OkCancel YesNo YesNoCancel],
      Ferro::Rfd::MessageDialogResult => %i[Yes No Ok Cancel],
    }.each do |enum, names|
      names.each do |name|
        value = enum.const_get(name, false)

        assert_kind_of enum, value
        assert_predicate value, :frozen?
        assert_equal name.to_s, value.debug
        refute_equal "#{enum}::#{name}", value.inspect
      end
      assert_raises(NoMethodError) { enum.new(:Other) }
    end
  end

  # MessageLevel derives Copy and Clone (src/message_dialog.rs:153), so a
  # Rust copy is the value itself, and the three constants stay the only
  # instances (docs/contributors/design/translation.md, the Copy row).
  # MessageButtons and MessageDialogResult derive no Copy, so they keep
  # their frozen, equal copies (test_a_tuple_variant_and_its_copies_are_frozen).
  def test_a_copy_of_a_message_level_is_the_level
    [Ferro::Rfd::MessageLevel::Info, Ferro::Rfd::MessageLevel::Warning, Ferro::Rfd::MessageLevel::Error].each do |level|
      assert_same level, level.dup
      assert_same level, level.clone
      assert_same level, level.clone(freeze: true)
      assert_same level, level.clone(freeze: nil)
      error = assert_raises(ArgumentError) { level.clone(freeze: false) }
      assert_equal "can't unfreeze Ferro::Rfd::MessageLevel", error.message
    end
  end

  # MessageLevel is fieldless and gives no discriminants
  # (src/message_dialog.rs:153-159), so Rust's `as` numbers the variants
  # in order (docs/contributors/design/translation.md, the fieldless-enum
  # row). The Rust test message_levels_cast_to_their_order pins rfd's.
  def test_to_i_is_the_integer_rusts_as_gives_a_level
    level = Ferro::Rfd::MessageLevel

    assert_equal [0, 1, 2], [level::Info, level::Warning, level::Error].map(&:to_i)
  end

  # Every variant of rfd's enums has the enum's type
  # (src/message_dialog.rs:161-187).
  def test_the_variants_with_data_are_of_their_enum
    buttons = Ferro::Rfd::MessageButtons
    result = Ferro::Rfd::MessageDialogResult

    assert_kind_of buttons, buttons::OkCustom.new("a")
    assert_kind_of buttons, buttons::OkCancelCustom.new("a", "b")
    assert_kind_of buttons, buttons::YesNoCancelCustom.new("a", "b", "c")
    assert_kind_of result, result::Custom.new("x")
    refute_operator buttons::OkCustom, :<, Data
    refute_operator result::Custom, :<, Data
  end

  # rfd derives Default with #[default] on Info, Ok, and Cancel
  # (src/message_dialog.rs:153-187).
  def test_defaults_are_rfds
    assert_same Ferro::Rfd::MessageLevel::Info, Ferro::Rfd::MessageLevel.default
    assert_same Ferro::Rfd::MessageButtons::Ok, Ferro::Rfd::MessageButtons.default
    assert_same Ferro::Rfd::MessageDialogResult::Cancel, Ferro::Rfd::MessageDialogResult.default
  end

  # rfd's tuple variants hold their Strings by position
  # (src/message_dialog.rs:168-176, :186), so the classes give them back
  # by position, for Ruby's array patterns, and name none of them.
  def test_the_tuple_variants_hold_their_labels_by_position
    buttons = Ferro::Rfd::MessageButtons
    result = Ferro::Rfd::MessageDialogResult

    assert_equal ["Got it"], buttons::OkCustom.new("Got it").to_a
    assert_equal %w[Save Discard], buttons::OkCancelCustom.new("Save", "Discard").deconstruct
    assert_equal %w[Y N C], buttons::YesNoCancelCustom.new("Y", "N", "C").to_a
    assert_equal ["Save"], result::Custom.new("Save").to_a

    case result::Custom.new("Save")
    in Ferro::Rfd::MessageDialogResult::Custom[label] then assert_equal "Save", label
    end
    buttons::YesNoCancelCustom.new("Y", "N", "C") => Ferro::Rfd::MessageButtons::YesNoCancelCustom[_, no, _]
    assert_equal "N", no
  end

  def test_the_tuple_variants_name_no_field
    variants = [
      Ferro::Rfd::MessageButtons::OkCustom.new("a"),
      Ferro::Rfd::MessageButtons::OkCancelCustom.new("a", "b"),
      Ferro::Rfd::MessageButtons::YesNoCancelCustom.new("a", "b", "c"),
      Ferro::Rfd::MessageDialogResult::Custom.new("a"),
    ]

    variants.each do |variant|
      %i[ok_text cancel_text yes_text no_text custom members to_h with].each do |name|
        refute_respond_to variant, name
      end
      assert_raises(NoMethodError) { variant.class.members }
    end
    assert_raises(TypeError) { Ferro::Rfd::MessageButtons::OkCustom.new(ok_text: "a") }
  end

  # Rust's type checker refuses a variant of the wrong arity or with a
  # field that is no String, where the variant is built.
  def test_a_tuple_variant_takes_exactly_its_strings
    buttons = Ferro::Rfd::MessageButtons

    assert_raises(ArgumentError) { buttons::OkCustom.new }
    assert_raises(ArgumentError) { buttons::OkCancelCustom.new("a") }
    assert_raises(ArgumentError) { buttons::YesNoCancelCustom.new("a", "b", "c", "d") }
    error = assert_raises(TypeError) { buttons::OkCancelCustom.new("a", :b) }
    assert_equal "no implicit conversion of Symbol into String", error.message
    assert_raises(TypeError) { Ferro::Rfd::MessageDialogResult::Custom.new(nil) }
  end

  # A variant's labels are Rust Strings, which cannot hold text that is not
  # UTF-8, so the variant refuses it where it is built, as magnus would
  # where the dialog runs.
  def test_a_tuple_variant_refuses_text_that_is_not_utf8
    variants = [
      -> { Ferro::Rfd::MessageButtons::OkCustom.new(NOT_UTF8) },
      -> { Ferro::Rfd::MessageButtons::OkCancelCustom.new("Save", NOT_UTF8) },
      -> { Ferro::Rfd::MessageButtons::YesNoCancelCustom.new("Save", "Discard", NOT_UTF8) },
      -> { Ferro::Rfd::MessageDialogResult::Custom.new(NOT_UTF8) },
    ]

    variants.each do |variant|
      assert_equal "expected utf-8, got ASCII-8BIT", assert_raises(EncodingError) { variant.call }.message
    end
    error = assert_raises(EncodingError) { Ferro::Rfd::MessageButtons::OkCustom.new(BROKEN_UTF8) }
    assert_equal "invalid byte sequence in UTF-8", error.message
  end

  def test_a_tuple_variant_and_its_copies_are_frozen
    original = Ferro::Rfd::MessageButtons::OkCancelCustom.new(+"Save", +"Discard")

    [original, original.dup, original.clone, Marshal.load(Marshal.dump(original))].each do |copy|
      assert_predicate copy, :frozen?
      assert_predicate copy.to_a, :frozen?
      assert_equal original.to_a, copy.to_a
    end
    assert_raises(FrozenError) { original.to_a << "more" }
  end

  # The standard sets and results are frozen like the tuple variants, and so
  # are their copies, so Ractors share each copy too.
  def test_a_copy_of_a_unit_variant_is_frozen
    buttons = Ferro::Rfd::MessageButtons
    result = Ferro::Rfd::MessageDialogResult

    standard = %i[Ok OkCancel YesNo YesNoCancel].map { |name| buttons.const_get(name, false) } +
      %i[Yes No Ok Cancel].map { |name| result.const_get(name, false) }

    standard.each do |value|
      [value.dup, value.clone, Marshal.load(Marshal.dump(value))].each do |copy|
        assert_predicate copy, :frozen?, value.debug
        assert Ractor.shareable?(copy), value.debug
        assert_equal value.debug, copy.debug
      end
    end
  end

  # rfd's Display (src/message_dialog.rs:189-203).
  def test_results_display_as_rfd_does
    result = Ferro::Rfd::MessageDialogResult

    assert_equal %w[Yes No Ok Cancel], [result::Yes, result::No, result::Ok, result::Cancel].map(&:to_s)
    assert_equal "Custom(Save)", result::Custom.new("Save").to_s
    assert_equal "res: Ok", "res: #{result::Ok}"
  end

  # rfd derives PartialEq and Eq for MessageDialogResult, and no Hash
  # (src/message_dialog.rs:179), so == compares by variant and label, and
  # eql? and hash stay Ruby's identity, as translation.md has it.
  def test_results_compare_as_rfds_do
    result = Ferro::Rfd::MessageDialogResult

    assert_equal result::Custom.new("Save"), result::Custom.new("Save")
    refute_equal result::Custom.new("Save"), result::Custom.new("Discard")
    refute_equal result::Ok, result::Custom.new("Ok")
    assert_equal result::Yes, result::Yes
    refute_equal result::Custom.new("Save"), Class.new(result::Custom).new("Save")
  end

  def test_results_keep_rubys_eql_and_hash
    result = Ferro::Rfd::MessageDialogResult
    custom = result::Custom.new("Save")
    same = result::Custom.new("Save")

    refute custom.eql?(same)
    refute_equal custom.hash, same.hash
    assert_nil({ custom => 1 }[same])
    assert custom.eql?(custom)
    assert_equal custom.hash, custom.hash
    assert result::Ok.eql?(result::Ok)
    assert_equal result::Ok.hash, result::Ok.hash
    refute result::Ok.eql?(Marshal.load(Marshal.dump(result::Ok)))
    refute_equal result::Ok.hash, Marshal.load(Marshal.dump(result::Ok)).hash
  end

  # rfd derives no PartialEq, Eq, or Hash for MessageButtons
  # (src/message_dialog.rs:161), so a Rust caller cannot compare two sets and
  # the custom variants compare by identity, as Ruby's default has it.
  def test_custom_buttons_compare_by_identity
    buttons = Ferro::Rfd::MessageButtons

    [
      [buttons::OkCustom, ["a"]],
      [buttons::OkCancelCustom, %w[a b]],
      [buttons::YesNoCancelCustom, %w[a b c]],
    ].each do |klass, labels|
      set = klass.new(*labels)
      same = klass.new(*labels)

      refute_equal set, same
      refute set.eql?(same)
      refute_equal set.hash, same.hash
      assert_equal set, set
      assert set.eql?(set)
      assert_equal 1, { set => 1 }[set]
      assert_nil({ set => 1 }[same])
    end
  end

  # A value without PartialEq has no copy that equals it, so a copy is a new
  # object, unequal to its original, with the same labels.
  def test_a_copy_of_custom_buttons_is_a_new_unequal_object
    set = Ferro::Rfd::MessageButtons::OkCancelCustom.new("a", "b")

    [set.dup, set.clone, Marshal.load(Marshal.dump(set))].each do |copy|
      refute_same set, copy
      refute_equal set, copy
      refute set.eql?(copy)
      assert_equal set.to_a, copy.to_a
      assert_predicate copy, :frozen?
    end
  end

  # rfd derives Clone with PartialEq, so a copy equals its original.
  def test_a_copied_result_equals_its_original
    result = Ferro::Rfd::MessageDialogResult

    [result::Ok.clone, result::Ok.dup, Marshal.load(Marshal.dump(result::Ok))].each do |copy|
      assert_equal result::Ok, copy
    end
    refute_equal result::Ok, result::Cancel.dup
    refute_equal result::Ok, Object.new
  end

  # rfd derives Debug for its enums (src/message_dialog.rs:153, :161,
  # :179), and Rust formats the labels, quotes and escapes included.
  def test_variants_with_data_debug_as_rfd_derives
    buttons = Ferro::Rfd::MessageButtons
    result = Ferro::Rfd::MessageDialogResult

    assert_equal 'OkCustom("Got it")', buttons::OkCustom.new("Got it").debug
    assert_equal 'OkCancelCustom("Save", "Don\'t \\"Save\\"")',
      buttons::OkCancelCustom.new("Save", "Don't \"Save\"").debug
    assert_equal 'YesNoCancelCustom("a", "b\\n", "c")', buttons::YesNoCancelCustom.new("a", "b\n", "c").debug
    assert_equal 'OkCustom("x")', Class.new(buttons::OkCustom).new("x").debug
    assert_equal 'Custom("Save")', result::Custom.new("Save").debug
    assert_equal "Ok", result::Ok.dup.debug
  end

  def test_inspect_stays_rubys
    assert_match(/\A#<Ferro::Rfd::MessageLevel:0x\h+ @name=:Info>\z/, Ferro::Rfd::MessageLevel::Info.inspect)
    assert_match(/\A#<Ferro::Rfd::MessageButtons::OkCustom:0x\h+ @fields=\["Got it"\]>\z/,
      Ferro::Rfd::MessageButtons::OkCustom.new("Got it").inspect)
    assert_match(/\A#<Ferro::Rfd::MessageDialogResult::Custom:0x\h+ @fields=\["Save"\]>\z/,
      Ferro::Rfd::MessageDialogResult::Custom.new("Save").inspect)
  end
end
