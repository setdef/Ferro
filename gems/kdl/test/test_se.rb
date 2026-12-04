# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Ferro::Kdl::Se.to_string and .to_document, kdl's `se::to_string` and
# `se::to_document` (kdl 6.7.1 src/se.rs:81, :90), at Ruby's data. A Hash is
# a serde map, an Array a sequence, nil `None`, and the scalars serde's
# bool, integer, float, and str, so what each shape becomes is what the
# crate's serializers make of those: `DocumentSerializer` at the top
# (:102-297), `NodeValueSerializer` inside a node (:493-682), and
# `KdlValueSerializer` (:1095-1264) and `KeySerializer` (:916-1084) for an
# argument and a name.
class TestSe < Minitest::Test
  include KdlSuite

  Se = Ferro::Kdl::Se
  De = Ferro::Kdl::De

  # The crate's `simple_struct` test (src/se.rs:1739-1753), with a Hash for
  # the struct: each key is a node, and each scalar its argument.
  def test_a_hash_at_the_top_is_a_node_for_each_key
    assert_equal "name my-app\nport 8080\n", Se.to_string({ "name" => "my-app", "port" => 8080 })
  end

  # The crate's `hashmap` test (src/se.rs:1848-1858): the keys keep the
  # Hash's order.
  def test_the_nodes_keep_the_order_of_the_keys
    assert_equal "beta 2\nalpha 1\n", Se.to_string({ "beta" => 2, "alpha" => 1 })
  end

  # The crate's `nested_struct` test (src/se.rs:1755-1779): a Hash inside a
  # node is its children (NodeChildMapSerializer, :757-794). Each node the
  # crate makes has a format with nothing before its name
  # (src/node.rs:56-69), and the children it adds have none, so kdl writes
  # no indent before a child, no space before the brace, and a closing
  # brace indented by its node's level (src/node.rs:826-878).
  def test_a_hash_as_a_value_is_the_nodes_children
    text = Se.to_string({ "server" => { "host" => "localhost", "port" => 8080 } })

    assert_equal "server{\nhost localhost\nport 8080\n}\n", text
    assert_equal "a{\nb{\nc 1\n    }\n}\n", Se.to_string({ "a" => { "b" => { "c" => 1 } } })
  end

  # The crate's `boolean_and_null` and `option_some` tests
  # (src/se.rs:1781-1816), one level down, where they apply to a map: a
  # child whose first argument is `#false` or `#null` is left out
  # (src/se.rs:779-786), and a node with no child left has no block.
  def test_children_that_are_false_or_nil_are_left_out
    config = { "enabled" => true, "disabled" => false, "something" => 1, "nothing" => nil, "name" => "hello" }

    assert_equal "config{\nenabled #true\nsomething 1\nname hello\n}\n", Se.to_string({ "config" => config })
    assert_equal "a\n", Se.to_string({ "a" => { "b" => false, "c" => nil } })
  end

  # At the top the crate's map serializer keeps every key
  # (MapNodeSerializer, src/se.rs:364-387), unlike a struct's (:389-414).
  def test_at_the_top_false_and_nil_are_kept
    assert_equal "on #true\noff #false\nnothing #null\n", Se.to_string({ "on" => true, "off" => false, "nothing" => nil })
  end

  # The crate's `float_value` test (src/se.rs:1835-1846), and the floats
  # KDL spells as keywords.
  def test_floats_are_their_value
    text = Se.to_string({
"ratio" => 3.14,
"big" => 1.5e300,
"up" => Float::INFINITY,
"down" => -Float::INFINITY,
"none" => Float::NAN,
})

    assert_equal "ratio 3.14\nbig 1.5e300\nup #inf\ndown #-inf\nnone #nan\n", text
  end

  # An Array inside a node is its arguments (NodeSeqSerializer,
  # src/se.rs:684-701), and an empty one adds none.
  def test_an_array_as_a_value_is_the_nodes_arguments
    assert_equal "hosts a b 1 #null\nnone\n", Se.to_string({ "hosts" => ["a", "b", 1, nil], "none" => [] })
  end

  # An argument is one KDL value (KdlValueSerializer, src/se.rs:1203-1251),
  # so a container inside an Array inside a node raises the crate's error.
  def test_a_container_as_an_argument_raises_the_crates_error
    error = assert_raises(Se::Error) { Se.to_string({ "a" => [[1]] }) }

    assert_equal "sequences cannot be represented as a single KDL value", error.message
    error = assert_raises(Se::Error) { Se.to_string({ "a" => [{ "b" => 1 }] }) }

    assert_equal "maps cannot be represented as a single KDL value", error.message
  end

  # At the top an Array is a node named `-` for each item
  # (SeqNodeSerializer, src/se.rs:299-318), so an Array inside it is that
  # node's arguments and a Hash its children.
  def test_an_array_at_the_top_is_a_dash_node_for_each_item
    assert_equal "- 1\n- a\n- 1 2\n-{\nb 1\n}\n", Se.to_string([1, "a", [1, 2], { "b" => 1 }])
    assert_raises(Se::Error) { Se.to_string([[[1]]]) }
  end

  # A scalar at the top is one `-` node, and nil, serde's `None`, is an
  # empty document (src/se.rs:114-193).
  def test_a_scalar_at_the_top_is_one_dash_node
    assert_equal "- 1\n", Se.to_string(1)
    assert_equal "- 1.5\n", Se.to_string(1.5)
    assert_equal "- text\n", Se.to_string("text")
    assert_equal "- #true\n", Se.to_string(true)
    assert_equal "- #false\n", Se.to_string(false)
    assert_equal "", Se.to_string(nil)
  end

  def test_empty_containers_are_an_empty_document_at_the_top
    assert_equal "", Se.to_string({})
    assert_equal "", Se.to_string([])
    assert_equal "a\n", Se.to_string({ "a" => {} })
  end

  # Names and strings are quoted where KDL needs it.
  def test_names_and_strings_are_quoted_where_kdl_needs_it
    assert_equal "\"my key\" \"two words\"\n", Se.to_string({ "my key" => "two words" })
  end

  # The crate's KeySerializer (src/se.rs:916-1084) takes a scalar as a name,
  # in Rust's text for it, and refuses the rest with its own error.
  def test_a_key_that_is_not_a_string_is_named_by_its_text
    text = Se.to_string({ 1 => "a", 1.5 => "b", 2.0 => "c", true => "d" })

    assert_equal "\"1\" a\n\"1.5\" b\n\"2\" c\n\"true\" d\n", text
  end

  def test_a_key_the_crate_cannot_name_raises_its_error
    {
      nil => "None cannot be used as a KDL node name",
      [1] => "sequences cannot be used as KDL node names",
      { "a" => 1 } => "maps cannot be used as KDL node names",
    }.each do |key, message|
      error = assert_raises(Se::Error) { Se.to_string({ key => 1 }) }

      assert_equal message, error.message
    end
  end

  # An Integer is serde's i64, u64, i128, or u128, the first that holds it,
  # as kdl hands one to a deserializer (src/de.rs:501-509). The crate's
  # serializers take i64 and u64 and leave i128 and u128 to serde's
  # defaults, which refuse them (serde_core 1.0.229 src/ser/mod.rs:531-534,
  # :638-641).
  def test_integers_up_to_64_bits_are_their_value
    values = [(2 ** 63) - 1, -(2 ** 63), (2 ** 64) - 1, 0]

    assert_equal "a 9223372036854775807 -9223372036854775808 18446744073709551615 0\n", Se.to_string({ "a" => values })
  end

  def test_integers_past_64_bits_raise_serdes_error
    [2 ** 64, -(2 ** 63) - 1, (2 ** 127) - 1, -(2 ** 127)].each do |value|
      error = assert_raises(Se::Error) { Se.to_string({ "a" => value }) }

      assert_equal "i128 is not supported", error.message
    end
    [2 ** 127, (2 ** 128) - 1].each do |value|
      error = assert_raises(Se::Error) { Se.to_string([value]) }

      assert_equal "u128 is not supported", error.message
    end
  end

  # No Rust integer holds one past 128 bits, so it is refused as magnus
  # refuses a value out of a Rust type's range.
  def test_an_integer_past_128_bits_raises_range_error
    assert_raises(RangeError) { Se.to_string({ "a" => 2 ** 128 }) }
    assert_raises(RangeError) { Se.to_string({ "a" => -(2 ** 127) - 1 }) }
  end

  # The crate's special field names (`#0`, `#args`, `#rest`, `#@name`) are
  # read only from a struct's fields (src/se.rs:427-466, :800-842), which a
  # Hash is not, so the crate's `rename_props` (src/se.rs:1893-1918) has no
  # Ruby form, and such a key is a name like any other.
  def test_special_field_names_are_only_names
    data = { "server" => { '#@host' => "localhost", "#0" => 1, "#args" => [1, 2] } }

    assert_equal %(server{\n"\#@host" localhost\n"#0" 1\n"#args" 1 2\n}\n), Se.to_string(data)
  end

  # Ruby's data has no other classes: a Symbol, among others, is refused
  # wherever it is, as a key too.
  def test_a_value_of_another_class_raises_type_error
    [:name, Object.new, 1r, Ferro::Kdl::KdlValue.from(1)].each do |value|
      error = assert_raises(TypeError) { Se.to_string({ "a" => value }) }

      assert_equal "wrong argument type #{value.class} (expected Hash, Array, String, Integer, Float, true, false, " \
        "or nil)", error.message
    end
    assert_raises(TypeError) { Se.to_string({ name: 1 }) }
    assert_raises(TypeError) { Se.to_document(:name) }
  end

  def test_subclasses_of_hash_array_and_string_are_taken
    hash = Class.new(Hash)[{ "a" => Class.new(Array).new([Class.new(String).new("x")]) }]

    assert_equal "a x\n", Se.to_string(hash)
  end

  # Text converts as every text the gem takes does: to UTF-8, and a String
  # that is not valid text raises EncodingError.
  def test_text_converts_to_utf8
    assert_equal "é é\n", Se.to_string({ "é".encode(Encoding::ISO_8859_1) => "é".encode(Encoding::UTF_16LE) })
    assert_raises(EncodingError) { Se.to_string({ "a" => "\xFF".b.force_encoding(Encoding::UTF_8) }) }
  end

  # A container that holds itself would have the crate recurse without end
  # (translation.md, the error rule's cycle bullet), so it is refused first,
  # naming the classes on the cycle.
  def test_a_cycle_raises_argument_error_naming_what_it_holds
    array = []
    array << array
    hash = {}
    hash["x"] = [1, hash]
    keyed = {}
    keyed[[keyed]] = 1

    assert_equal "cycle: Array holds Array", assert_raises(ArgumentError) { Se.to_string(array) }.message
    assert_equal "cycle: Hash holds Array holds Hash",
      assert_raises(ArgumentError) { Se.to_document({ "top" => hash }) }.message
    assert_equal "cycle: Hash holds Array holds Hash", assert_raises(ArgumentError) { Se.to_string(keyed) }.message
  end

  # A container in two places is not a cycle.
  def test_a_container_held_twice_is_written_twice
    shared = [1, 2]

    assert_equal "a 1 2\nb 1 2\n", Se.to_string({ "a" => shared, "b" => shared })
  end

  # `to_document` (src/se.rs:90-96) answers the crate's document, which is
  # the caller's: unfrozen, and what to_string prints (src/se.rs:81-84). The
  # crate's `to_document_roundtrip` test (src/se.rs:1875-1891).
  def test_to_document_answers_a_document_of_the_callers_own
    document = Se.to_document({ "name" => "test", "port" => 3000 })

    assert_instance_of Ferro::Kdl::KdlDocument, document
    refute_predicate document, :frozen?
    assert_equal 2, document.nodes.size
    assert_equal Ferro::Kdl::KdlValue.from("test"), document.get("name").get(0)
    assert_equal Ferro::Kdl::KdlValue.from(3000), document.get("port").get(0)
    assert_equal "name test\nport 3000\n", document.to_s
    document.nodes_mut { |nodes| nodes << Ferro::Kdl::KdlNode.new("more") }

    assert_equal "name test\nport 3000\nmore\n", document.to_s
  end

  def test_to_document_raises_what_to_string_raises
    assert_raises(Se::Error) { Se.to_document({ nil => 1 }) }
    assert_equal "", Se.to_document(nil).to_s
  end

  # Ruby's data read back with De.from_str is the data written, where every
  # value survives the trip.
  def test_data_round_trips_through_de
    data = {
      "name" => "my-app",
      "port" => 8080,
      "ratio" => 0.5,
      "on" => true,
      "off" => false,
      "nothing" => nil,
      "hosts" => %w[a b],
      "server" => { "host" => "localhost", "tls" => true, "inner" => { "depth" => 2 } },
    }

    assert_equal data, De.from_str(Se.to_string(data))
  end

  # A child that is false or nil is left out, so the trip loses it.
  def test_the_trip_loses_children_that_are_false_or_nil
    assert_equal({ "a" => true }, De.from_str(Se.to_string({ "a" => { "b" => nil } })))
  end

  # The crate's `Error` holds a message (src/se.rs:42-62).
  def test_the_error_is_a_standard_error_with_the_crates_debug
    error = assert_raises(Se::Error) { Se.to_string({ nil => 1 }) }

    assert_kind_of StandardError, error
    refute_kind_of Ferro::Kdl::KdlError, error
    assert_equal 'Error { msg: "None cannot be used as a KDL node name" }', error.debug
  end

  # serde's `ser::Error::custom` (src/se.rs:56-62) is Error.new.
  def test_an_error_made_with_a_message_is_serdes_custom_error
    error = Se::Error.new("not a port")

    assert_equal "not a port", error.message
    assert_equal 'Error { msg: "not a port" }', error.debug
  end
end
