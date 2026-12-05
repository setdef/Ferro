# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The description of a type in serde's data model, which De.from_str and Se
# take where a Rust caller names `T` (gems/kdl/docs/contributors/design.md,
# "serde's data model"): what each form is, what each refuses, and the
# cycles the crate would follow without end.
class TestModel < Minitest::Test
  include KdlSuite

  De = Ferro::Kdl::De
  Se = Ferro::Kdl::Se

  Point = Data.define(:x, :y)
  Marker = Data.define
  Node = Data.define(:value, :next)

  # A Rust type can hold itself through a `Box` or a `Vec`, and a
  # description holds itself the same way.
  def test_a_type_can_hold_itself
    node = [:struct, Node, { value: :i32 }]
    node.last[:next] = [:option, node]
    value = Node.new(value: 1, next: Node.new(value: 2, next: nil))
    text = Se.to_string(node, value)

    assert_equal "value 1\nnext{\nvalue 2\n}\n", text
    assert_equal value, De.from_str(node, text)
  end

  # A type that holds itself through option and newtype struct alone reads
  # and writes one place again and again, which the crate would do without
  # end, so both refuse it first, naming what the cycle holds.
  def test_a_type_that_holds_itself_without_end_is_refused
    looped = [:newtype_struct, "Looped"]
    looped << [:option, looped]

    assert_equal "cycle: newtype_struct Looped holds option holds newtype_struct Looped",
      assert_raises(ArgumentError) { De.from_str(looped, "a 1") }.message
    assert_raises(ArgumentError) { Se.to_string(looped, 1) }
  end

  # When a node's enum has no single string, child, or property to name its
  # variant, the crate names it by the node and reads the same node as the
  # variant's value (src/de.rs:994-1000), so a newtype variant that holds
  # its own enum reads that node without end, and De refuses the type. Se
  # writes the variant's value, which is another Ruby value, so it takes
  # the type.
  def test_an_enum_that_reads_its_own_node_without_end_is_refused_by_de
    wrapped = [:enum, "Wrapped", variants = {}]
    variants[:A] = [:newtype, [:option, wrapped]]
    variants[:B] = :unit

    assert_equal "cycle: option holds enum Wrapped::A holds option",
      assert_raises(ArgumentError) { De.from_str(wrapped, "A 1 2") }.message
    assert_equal "A B\n", Se.to_string(wrapped, { A: :B })
  end

  def test_each_form_refuses_what_it_does_not_take
    {
      :str => ArgumentError,
      :struct => ArgumentError,
      [:seq] => ArgumentError,
      [:map, :string] => ArgumentError,
      [:tuple] => ArgumentError,
      [:tuple, *Array.new(17, :u8)] => ArgumentError,
      [:nope, :u8] => ArgumentError,
      [:struct, Point, { x: :i32 }] => ArgumentError,
      [:struct, Point, { x: :i32, y: :i32, z: :i32 }] => ArgumentError,
      [:struct, Data.define(:x), { x: :i32 }] => ArgumentError,
      [:unit_struct, Point] => ArgumentError,
      [:enum, "E", { A: [:newtype] }] => ArgumentError,
      [:enum, "E", { A: :newtype }] => ArgumentError,
      "string" => TypeError,
      1 => TypeError,
      [:struct, Struct.new(:x), { x: :i32 }] => TypeError,
      [:struct, Point, [:x, :y]] => TypeError,
      [:enum, :E, { A: :unit }] => TypeError,
      [:enum, "E", { "A" => :unit }] => TypeError,
      [:newtype_struct, :Port, :u16] => TypeError,
    }.each do |type, error|
      assert_raises(error, type.inspect) { De.from_str(type, "") }
    end
  end

  # A description is checked before the crate is called, so the refusal is
  # the description's, whatever the text.
  def test_a_refusal_names_what_is_wrong
    assert_match(/has no members/, assert_raises(ArgumentError) { De.from_str([:unit_struct, Point], "x 1") }.message)
    assert_match(/anonymous/,
      assert_raises(ArgumentError) { Se.to_string([:struct, Data.define(:x), { x: :i32 }], nil) }.message)
    assert_match(/fields of/, assert_raises(ArgumentError) { Se.to_string([:struct, Point, { x: :i32 }], nil) }.message)
  end

  # serde takes each name whole, but the native layer reads a name through
  # Ruby's symbol table as a C string, which ends at a NUL byte, so a name
  # that holds one would reach serde cut short: a member :"a\0b" would read
  # and write as the field `a`. The description is refused instead, naming
  # the name.
  def test_a_name_that_holds_a_nul_byte_is_refused
    held = Data.define(:"a\x00b")
    [
      [:struct, held, { "a\x00b": :i32 }],
      [:enum, "E", { A: [:struct, held, { "a\x00b": :i32 }] }],
      [:newtype_struct, "Port\0", :u16],
      [:tuple_struct, "Pair\0", :u8, :u8],
      [:enum, "Shape\0", { Dot: :unit }],
      [:enum, "Shape", { "Dot\x00": :unit }],
    ].each do |type|
      [-> { De.from_str(type, "") }, -> { Se.to_string(type, nil) }].each do |call|
        assert_match(/\A".*\\(u0000|x00).*" holds a NUL byte/, assert_raises(ArgumentError, type.inspect, &call).message)
      end
    end
  end

  # serde reads no byte array into a type it owns, and writes no
  # `IgnoredAny`.
  def test_bytes_only_write_and_ignored_any_only_reads
    assert_raises(ArgumentError) { De.from_str(:bytes, "") }
    assert_raises(ArgumentError) { Se.to_string(:ignored_any, nil) }
  end

  # De and Se take one argument, or a type and one argument.
  def test_the_arity
    assert_raises(ArgumentError) { De.from_str }
    assert_raises(ArgumentError) { De.from_str(:any, "", "") }
    assert_raises(ArgumentError) { Se.to_string }
    assert_raises(ArgumentError) { Se.to_document(:any, nil, nil) }
  end

  # A unit struct's class has no members, and an instance stands for it,
  # which the crate writes as `#null` inside a node and reads from a flag.
  def test_a_unit_struct
    assert_equal "- #null\n- 1\n", Se.to_string([:tuple, [:unit_struct, Marker], :u8], [Marker.new, 1])
    assert_equal [Marker.new], De.from_str([:seq, [:unit_struct, Marker]], "-")
  end
end
