# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlValue, its variants, and what the crate's derives and impls give them
# (docs/contributors/design/translation.md, "Equality and copies").
class TestValue < Minitest::Test
  include KdlSuite

  Value = Ferro::Kdl::KdlValue
  Str = Value::String
  Int = Value::Integer
  Flt = Value::Float
  Bool = Value::Bool
  Null = Value::Null

  I128_MAX = (2 ** 127) - 1
  I128_MIN = -(2 ** 127)

  # What kdl 6.7.1 computes for two values, from test/fixtures/value_pairs.txt:
  # the Rust test beside value.rs checks each row against the crate.
  Pair = Struct.new(:left, :right, :eq, :cmp, :lt, :le, :gt, :ge)

  PAIRS = File.readlines(File.join(ROOT, "test", "fixtures", "value_pairs.txt"), chomp: true)
    .reject { |line| line.start_with?("#") || line.empty? }
    .map do |line|
      left, right, eq, cmp, lt, le, gt, ge = line.split
      Pair.new(left, right, eq == "true", { "less" => -1, "equal" => 0, "greater" => 1, "none" => nil }.fetch(cmp),
        lt == "true", le == "true", gt == "true", ge == "true")
    end.freeze

  # The value a fixture token names: S:text, I:number, F:number, B:bool, or N.
  def value(token)
    kind, rest = token.split(":", 2)
    case kind
    when "S" then Str.new(rest)
    when "I" then Int.new(Integer(rest))
    when "F" then Flt.new(float(rest))
    when "B" then Bool.new(rest == "true")
    else Null
    end
  end

  def float(text)
    {
"nan" => Float::NAN,
"inf" => Float::INFINITY,
"-inf" => -Float::INFINITY,
"max" => Float::MAX,
"-max" => -Float::MAX,
}.fetch(text) { Float(text) }
  end

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the plain_ident_test of kdl 6.7.1 src/value.rs:172-177,
  #   through Display, since is_plain_ident is not public
  #++

  def test_a_string_that_is_a_plain_identifier_prints_without_quotes
    assert_equal "foo123,bar", Str.new("foo123,bar").to_s
    assert_equal "foo123~!@$%^&*.:'|?+<>,", Str.new("foo123~!@$%^&*.:'|?+<>,").to_s
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_each_variant_holds_its_one_field_and_is_frozen
    [[Str, "a"], [Int, 1], [Flt, 1.5], [Bool, true]].each do |klass, field|
      value = klass.new(field)

      assert_predicate value, :frozen?
      assert_equal [field], value.deconstruct
      assert_equal [field], value.to_a
      assert_kind_of Value, value
    end
    assert_predicate Null, :frozen?
    assert_kind_of Value, Null
  end

  def test_a_string_field_is_a_frozen_copy
    text = +"abc"
    value = Str.new(text)
    text << "d"

    assert_equal "abc", value.as_string
    assert_predicate value.as_string, :frozen?
    assert_equal Encoding::UTF_8, value.as_string.encoding
  end

  def test_a_string_in_another_encoding_is_converted_to_utf8
    value = Str.new("é".encode("UTF-16LE"))

    assert_equal "é", value.as_string
    assert_equal Encoding::UTF_8, value.as_string.encoding
    assert_raises(EncodingError) { Str.new("\xff".b) }
  end

  def test_each_variant_refuses_a_value_of_another_class
    [:a, 1, nil, 1.5, [], true].each { |wrong| assert_raises(TypeError) { Str.new(wrong) } }
    ["1", 1.0, nil, true, Rational(1, 2), Object.new].each { |wrong| assert_raises(TypeError) { Int.new(wrong) } }
    ["1.0", 1, nil, Rational(1, 2), :a, true].each { |wrong| assert_raises(TypeError) { Flt.new(wrong) } }
    ["true", 1, nil, :true, 0, Object.new].each { |wrong| assert_raises(TypeError) { Bool.new(wrong) } }
  end

  def test_an_integer_holds_both_ends_of_i128
    assert_equal I128_MAX, Int.new(I128_MAX).as_integer
    assert_equal I128_MIN, Int.new(I128_MIN).as_integer
    assert_equal "170141183460469231731687303715884105727", Int.new(I128_MAX).to_s
    assert_equal "-170141183460469231731687303715884105728", Int.new(I128_MIN).to_s
    assert_equal "Integer(170141183460469231731687303715884105727)", Int.new(I128_MAX).debug
    assert_equal Int.new(I128_MAX), Int.new(I128_MAX)
    assert_operator Int.new(I128_MIN), :<, Int.new(I128_MAX)
  end

  def test_an_integer_beyond_i128_raises_range_error
    assert_raises(RangeError) { Int.new(I128_MAX + 1) }
    assert_raises(RangeError) { Int.new(I128_MIN - 1) }
    assert_raises(RangeError) { Int.new(10 ** 100) }
    assert_raises(RangeError) { Value.from(I128_MAX + 1) }
  end

  def test_a_float_holds_nan_and_both_infinities
    assert_predicate Flt.new(Float::NAN).as_float, :nan?
    assert_equal Float::INFINITY, Flt.new(Float::INFINITY).as_float
    assert_equal(-Float::INFINITY, Flt.new(-Float::INFINITY).as_float)
    assert_equal "#nan", Flt.new(Float::NAN).to_s
    assert_equal "#inf", Flt.new(Float::INFINITY).to_s
    assert_equal "#-inf", Flt.new(-Float::INFINITY).to_s
  end

  def test_the_is_and_as_methods_answer_for_their_own_variant_only
    values = { string: Str.new("s"), integer: Int.new(2), float: Flt.new(3.5), bool: Bool.new(false), null: Null }
    fields = { string: "s", integer: 2, float: 3.5, bool: false }
    values.each do |kind, value|
      values.each_key do |asked|
        assert_equal kind == asked, value.public_send(:"is_#{asked}"), "#{kind}.is_#{asked}"
      end
      fields.each_key do |asked|
        expected = (kind == asked) ? fields.fetch(kind) : nil

        if expected.nil?
          assert_nil value.public_send(:"as_#{asked}"), "#{kind}.as_#{asked}"
        else
          assert_equal expected, value.public_send(:"as_#{asked}"), "#{kind}.as_#{asked}"
        end
      end
    end
  end

  def test_as_bool_answers_false_for_false_and_nil_for_another_variant
    assert_equal false, Bool.new(false).as_bool
    assert_nil Int.new(0).as_bool
  end

  def test_to_s_writes_kdl_text
    {
      Str.new("a b") => "\"a b\"",
      Str.new("ab") => "ab",
      Str.new("") => "\"\"",
      Str.new("true") => "\"true\"",
      Str.new("a\"\\\n\r\t\b\f") => "\"a\\\"\\\\\\n\\r\\t\\b\\f\"",
      Int.new(-7) => "-7",
      Flt.new(1.0) => "1.0",
      Flt.new(1.5e300) => "1.5e300",
      Flt.new(-0.0) => "-0.0",
      Bool.new(true) => "#true",
      Bool.new(false) => "#false",
      Null => "#null",
    }.each { |value, text| assert_equal text, value.to_s }
    assert_equal Encoding::UTF_8, Str.new("é").to_s.encoding
    refute_predicate Null.to_s, :frozen?
  end

  def test_debug_is_the_crates_debug_text
    {
      Str.new("a\"b") => "String(\"a\\\"b\")",
      Int.new(1) => "Integer(1)",
      Flt.new(1.0) => "Float(1.0)",
      Flt.new(Float::NAN) => "Float(NaN)",
      Flt.new(-Float::INFINITY) => "Float(-inf)",
      Bool.new(true) => "Bool(true)",
      Null => "Null",
    }.each { |value, text| assert_equal text, value.debug }
  end

  def test_equality_follows_the_crate_for_every_pair
    PAIRS.each do |pair|
      left = value(pair.left)
      right = value(pair.right)

      assert_equal pair.eq, left == right, "#{pair.left} == #{pair.right}"
      assert_equal pair.eq, left.eql?(right), "#{pair.left}.eql?(#{pair.right})"
      assert_equal pair.eq, right == left, "#{pair.right} == #{pair.left}"
    end
  end

  def test_equal_values_hash_alike_and_a_hash_follows_eql
    PAIRS.select(&:eq).each do |pair|
      assert_equal value(pair.left).hash, value(pair.right).hash, "#{pair.left} and #{pair.right}"
    end
    assert_kind_of Integer, Str.new("a").hash
    refute_equal Str.new("a").hash, Str.new("b").hash
    refute_equal Int.new(1).hash, Int.new(2).hash
    table = { Flt.new(Float::NAN) => :found }

    assert_equal :found, table[Flt.new(Float::NAN)]
    assert_equal 2, [Str.new("a"), Str.new("a"), Null, Null].uniq.size
  end

  def test_nan_and_infinity_equal_what_the_crate_says
    assert_equal Flt.new(Float::NAN), Flt.new(Float::NAN)
    assert_equal Flt.new(Float::NAN), Flt.new(0.0)
    assert_equal Flt.new(Float::INFINITY), Flt.new(Float::MAX)
    assert_equal Flt.new(-Float::INFINITY), Flt.new(-Float::MAX)
    refute_equal Flt.new(Float::INFINITY), Flt.new(-Float::INFINITY)
    refute_equal Flt.new(1.0), Int.new(1)
    refute_equal Int.new(1), Flt.new(1.0)
    assert_equal Null, Null.dup
    refute_equal Null, Bool.new(false)
  end

  def test_a_value_equals_no_other_class
    refute_equal Str.new("a"), "a"
    refute_equal Int.new(1), 1
    refute_equal Null, nil
    refute Bool.new(true).eql?(true)
  end

  def test_ordering_follows_the_crate_for_every_pair
    PAIRS.each do |pair|
      left = value(pair.left)
      right = value(pair.right)
      shown = "#{pair.left} and #{pair.right}"

      if pair.cmp.nil?
        assert_nil left <=> right, "#{shown} <=>"
      else
        assert_equal pair.cmp, left <=> right, "#{shown} <=>"
      end
      assert_equal pair.lt, left < right, "#{shown} <"
      assert_equal pair.le, left <= right, "#{shown} <="
      assert_equal pair.gt, left > right, "#{shown} >"
      assert_equal pair.ge, left >= right, "#{shown} >="
    end
  end

  def test_ordering_is_partial_without_comparable
    refute_includes Value.ancestors, Comparable
    refute_respond_to Str.new("a"), :clamp
    refute_respond_to Str.new("a"), :between?
    nan = Flt.new(Float::NAN)

    assert_nil nan <=> nan
    refute_operator nan, :<, nan
    refute_operator nan, :<=, nan
    refute_operator nan, :>, nan
    refute_operator nan, :>=, nan
    assert_equal nan, nan
  end

  def test_the_variants_order_in_declaration_order
    ordered = [Str.new("z"), Int.new(0), Flt.new(0.0), Bool.new(false), Null]

    assert_equal ordered, ordered.reverse.sort { |a, b| a <=> b }
    assert_equal [-1, 1], [Str.new("a") <=> Str.new("b"), Str.new("b") <=> Str.new("a")]
  end

  def test_a_comparison_with_another_class
    assert_nil Str.new("a") <=> "a"
    assert_nil Int.new(1) <=> 1
    assert_nil Null <=> nil
    error = assert_raises(ArgumentError) { Int.new(1) < 1 }

    assert_match(/comparison of Ferro::Kdl::KdlValue::Integer with 1 failed/, error.message)
    assert_raises(ArgumentError) { Str.new("a") >= "a" }
    assert_raises(ArgumentError) { Null <= nil }
    assert_raises(ArgumentError) { Null > Object.new }
  end

  def test_from_chooses_the_variant_by_class
    assert_equal Str.new("a"), Value.from("a")
    assert_equal Int.new(1), Value.from(1)
    assert_equal Int.new(I128_MIN), Value.from(I128_MIN)
    assert_equal Flt.new(1.5), Value.from(1.5)
    assert_equal Bool.new(true), Value.from(true)
    assert_equal Bool.new(false), Value.from(false)
    assert_same Null, Value.from(nil)
    assert_instance_of Flt, Value.from(1.0)
    assert_instance_of Int, Value.from(1)
  end

  def test_from_a_value_answers_that_value
    [Str.new("a"), Int.new(1), Null].each { |value| assert_same value, Value.from(value) }
  end

  def test_from_refuses_what_no_from_impl_stands_for
    [:a, [1], { a: 1 }, 1r, 1i, Object.new, 1..2].each do |wrong|
      error = assert_raises(TypeError) { Value.from(wrong) }

      assert_match(/no implicit conversion of .* into Ferro::Kdl::KdlValue/, error.message)
    end
  end

  def test_a_value_matches_patterns_as_rust_does
    result = case Int.new(4)
    in Str[text] then [:string, text]
    in Int[number] then [:integer, number]
    end

    assert_equal [:integer, 4], result
    assert null?(Null)
    refute null?(Int.new(1))
  end

  def null?(value)
    case value
    in Value::Null then true
    else false
    end
  end

  def test_dup_and_clone_make_another_equal_frozen_value
    [Str.new("a"), Int.new(1), Flt.new(Float::NAN), Bool.new(true), Null].each do |value|
      [value.dup, value.clone].each do |copy|
        assert_equal value, copy
        assert_predicate copy, :frozen?
        assert_instance_of value.class, copy
      end
      assert_predicate value.clone(freeze: false), :frozen?
    end
  end

  def test_marshal_round_trips_a_frozen_equal_value
    [Str.new("a"), Int.new(I128_MAX), Flt.new(1.5), Bool.new(false), Null].each do |value|
      loaded = Marshal.load(Marshal.dump(value))

      assert_equal value, loaded
      assert_predicate loaded, :frozen?
      assert_instance_of value.class, loaded
    end
  end

  def test_a_value_is_shareable_between_ractors
    [Str.new("a"), Int.new(1), Flt.new(1.5), Bool.new(true), Null].each do |value|
      assert Ractor.shareable?(value), value.debug
    end
  end

  def test_the_variant_classes_have_no_other_readers
    refute_respond_to Str.new("a"), :value
    refute_respond_to Int.new(1), :first
    refute_respond_to Null, :to_a
  end
end
