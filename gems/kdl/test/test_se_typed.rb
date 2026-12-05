# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Ferro::Kdl::Se.to_string and .to_document with a type: kdl's
# `se::to_string::<T>` and `se::to_document::<T>` (kdl 6.7.1 src/se.rs:81,
# :90) for a value of the type a Ruby caller describes in serde's data
# model. Most tests port the crate's own (src/se.rs:1735-2030) and its
# module's example (:19-32), with a Data class for each derived struct, and
# the rest reach each of the crate's serializer methods a Rust type reaches.
class TestSeTyped < Minitest::Test
  include KdlSuite

  Se = Ferro::Kdl::Se
  De = Ferro::Kdl::De

  Config = Data.define(:name, :port)
  Server = Data.define(:host, :port)
  Holder = Data.define(:server)
  Flags = Data.define(:enabled, :disabled, :something, :nothing)
  Named = Data.define(:name)
  Colored = Data.define(:color)
  Ratio = Data.define(:ratio)
  Ported = Data.define(:port)
  Props = Data.define(:"\#@host", :"\#@port")
  Positional = Data.define(:"#0", :"\#@port")
  Command = Data.define(:"#0", :"#args", :"#rest")
  Commanded = Data.define(:command)
  Up = Data.define(:"#0", :"how-high", :enabled)
  Marker = Data.define
  Annotated = Data.define(:"#0#type")

  CONFIG = [:struct, Config, { name: :string, port: :u16 }].freeze
  COMMAND = [
    :enum,
    "Command",
    {
        up: [:struct, Up, { "#0": :string, "how-high": [:option, :u64], enabled: :bool }],
        down: [:newtype, :u64],
        left: [:tuple, :u64, :u64],
        right: :unit,
      },
].freeze

  # simple_struct (src/se.rs:1739-1753) and the module's example.
  def test_a_struct_is_a_node_for_each_field
    assert_equal "name my-app\nport 8080\n", Se.to_string(CONFIG, Config.new(name: "my-app", port: 8080))
  end

  # nested_struct (src/se.rs:1755-1779).
  def test_a_struct_inside_a_struct_is_the_nodes_children
    text = Se.to_string([:struct, Holder, { server: [:struct, Server, { host: :string, port: :u16 }] }],
      Holder.new(server: Server.new(host: "localhost", port: 8080)))

    assert_equal "server{\nhost localhost\nport 8080\n}\n", text
  end

  # boolean_and_null and option_some (src/se.rs:1781-1816): a field that is
  # `false` or `None` is left out, at the top too, as a struct's fields are.
  def test_false_and_none_fields_are_left_out
    type = [:struct, Flags, { enabled: :bool, disabled: :bool, something: [:option, :u64], nothing: [:option, :u64] }]

    assert_equal "enabled #true\nsomething 1\n",
      Se.to_string(type, Flags.new(enabled: true, disabled: false, something: 1, nothing: nil))
    assert_equal "name hello\n", Se.to_string([:struct, Named, { name: [:option, :string] }], Named.new(name: "hello"))
  end

  # unit_enum (src/se.rs:1818-1833): a unit variant is its name.
  def test_a_unit_variant_is_its_name
    color = [:enum, "Color", { Red: :unit }]

    assert_equal "color Red\n", Se.to_string([:struct, Colored, { color: }], Colored.new(color: :Red))
  end

  # float_value and hashmap (src/se.rs:1835-1858).
  def test_a_float_and_a_map
    assert_equal "ratio 3.14\n", Se.to_string([:struct, Ratio, { ratio: :f64 }], Ratio.new(ratio: 3.14))
    assert_equal "alpha 1\nbeta 2\n", Se.to_string([:map, :string, :i32], { "alpha" => 1, "beta" => 2 })
  end

  # newtype_struct (src/se.rs:1860-1873).
  def test_a_newtype_struct_is_its_value
    assert_equal "port 8080\n", Se.to_string([:struct, Ported, { port: [:newtype_struct, "Port", :u16] }],
      Ported.new(port: 8080))
  end

  # to_document_roundtrip (src/se.rs:1875-1891).
  def test_to_document_answers_the_document
    document = Se.to_document(CONFIG, Config.new(name: "test", port: 3000))

    assert_equal 2, document.nodes.size
    assert_equal Ferro::Kdl::KdlValue.from("test"), document.get("name").get(0)
    assert_equal Ferro::Kdl::KdlValue.from(3000), document.get("port").get(0)
  end

  # rename_props and rename_args (src/se.rs:1893-1945): `#@name` is a
  # property, and `#0` an argument, of the struct's node.
  def test_hash_names_write_properties_and_arguments
    assert_equal "server host=localhost port=8080\n",
      Se.to_string([:struct, Holder, { server: [:struct, Props, { '#@host': :string, '#@port': :u16 }] }],
        Holder.new(server: Props.new("localhost", 8080)))
    assert_equal "server localhost port=8080\n",
      Se.to_string([:struct, Holder, { server: [:struct, Positional, { "#0": :string, '#@port': :u16 }] }],
        Holder.new(server: Positional.new("localhost", 8080)))
  end

  # rename_all_args (src/se.rs:1947-1976): the crate writes `#args` and
  # `#rest` whole, each after what came before, inside a struct's node.
  def test_args_and_rest_are_each_written_whole
    type = [
      :struct,
      Commanded,
      { command: [:struct, Command, { "#0": :string, "#args": [:seq, :string], "#rest": [:seq, :string] }] },
]
    text = Se.to_string(type, Commanded.new(command: Command.new("run", %w[run --verbose --output], %w[--verbose --output])))

    assert_equal "command run run --verbose --output --verbose --output\n", text
  end

  # complex_enum (src/se.rs:1978-2029): each kind of variant inside a node.
  def test_each_kind_of_variant_inside_a_node
    type = [:struct, Commanded, { command: COMMAND }]

    assert_equal "command sky{\nup{\nhow-high 1\n    }\n}\n",
      Se.to_string(type, Commanded.new(command: { up: Up.new("sky", 1, false) }))
    assert_equal "command{\ndown 4\n}\n", Se.to_string(type, Commanded.new(command: { down: 4 }))
    assert_equal "command{\nleft 1 2\n}\n", Se.to_string(type, Commanded.new(command: { left: [1, 2] }))
    assert_equal "command right\n", Se.to_string(type, Commanded.new(command: :right))
  end

  # At the top, a variant is a node named for it (src/se.rs:203-297). The
  # crate's struct variant there writes each field into a node it then
  # drops, so the variant's node is empty, and its `#N` must still be a
  # number (src/se.rs:427-475).
  def test_each_kind_of_variant_at_the_top
    assert_equal "- right\n", Se.to_string(COMMAND, :right)
    assert_equal "down 4\n", Se.to_string(COMMAND, { down: 4 })
    assert_equal "left 1\nleft 2\n", Se.to_string(COMMAND, { left: [1, 2] })
    assert_equal "up{\n}\n", Se.to_string(COMMAND, { up: Up.new("sky", 1, true) })
    typed = [:enum, "Typed", { up: [:struct, Annotated, { "#0#type": :string }] }]

    assert_equal "Failed to parse index rename #0#type: invalid digit found in string",
      assert_raises(Se::Error) { Se.to_string(typed, { up: Annotated.new("t") }) }.message
  end

  # serde's tuple, tuple struct, and bytes write as a sequence does, and the
  # crate's errors name each where it cannot write one (src/se.rs:1036-1063,
  # :1199-1225, :1151-1155).
  def test_tuples_and_bytes_name_themselves_in_the_crates_errors
    assert_equal "- 1\n- 2\n", Se.to_string([:tuple, :u8, :u8], [1, 2])
    assert_equal "- 1\n- 2\n", Se.to_string([:tuple_struct, "Point", :u8, :u8], [1, 2])
    assert_equal "- 97\n- 98\n", Se.to_string(:bytes, "ab")
    {
      [:tuple, :u8] => "tuples cannot be used as KDL node names",
      [:tuple_struct, "Point", :u8] => "tuple structs cannot be used as KDL node names",
      :bytes => "bytes cannot be used as KDL node names",
      [:seq, :u8] => "sequences cannot be used as KDL node names",
    }.each do |key, message|
      value = (key == :bytes) ? "a" : [1]

      assert_equal message, assert_raises(Se::Error) { Se.to_string([:map, key, :u8], { value => 1 }) }.message
    end
    assert_equal "bytes cannot be directly represented as a KDL value",
      assert_raises(Se::Error) { Se.to_string([:map, :string, [:seq, :bytes]], { "a" => ["b"] }) }.message
  end

  # A unit struct is named by its struct where the crate needs a name
  # (src/se.rs:976-978), and is `#null` elsewhere.
  def test_a_unit_struct_names_a_node_by_its_struct
    assert_equal "Marker 1\n", Se.to_string([:map, [:unit_struct, Marker], :u8], { Marker.new => 1 })
    assert_equal "key #null\n", Se.to_string([:map, :string, [:unit_struct, Marker]], { "key" => Marker.new })
    assert_equal "unit cannot be used as a KDL node name",
      assert_raises(Se::Error) { Se.to_string([:map, :unit, :u8], { nil => 1 }) }.message
  end

  # Each Rust width converts as magnus converts an Integer, and the crate
  # refuses `i128` and `u128` with serde's text.
  def test_integers_convert_to_their_width
    assert_equal "key 255\n", Se.to_string([:map, :string, :u8], { "key" => 255 })
    assert_raises(RangeError) { Se.to_string([:map, :string, :u8], { "key" => 256 }) }
    assert_equal "i128 is not supported", assert_raises(Se::Error) { Se.to_string([:map, :string, :i128], { "key" => 1 }) }.message
    assert_equal "key 1.100000023841858\n", Se.to_string([:map, :string, :f32], { "key" => 1.1 })
    assert_equal "key x\n", Se.to_string([:map, :string, :char], { "key" => "x" })
  end

  # `:f32` converts a Float as Rust's `as` does: past f32's range it is
  # infinity, and below it zero.
  def test_a_float_outside_f32s_range_is_written_as_infinity_or_zero
    assert_equal "x #inf\n", Se.to_string([:map, :string, :f32], { "x" => 1e300 })
    assert_equal "x #-inf\n", Se.to_string([:map, :string, :f32], { "x" => -1e300 })
    assert_equal "x 0.0\n", Se.to_string([:map, :string, :f32], { "x" => 1e-50 })
    assert_equal "x 1e300\n", Se.to_string({ "x" => 1e300 })
  end

  # What Se writes for a type, De reads back as the same Ruby value.
  def test_a_value_round_trips_through_de
    value = Commanded.new(command: { left: [1, 2] })
    type = [:struct, Commanded, { command: COMMAND }]

    assert_equal value, De.from_str(type, Se.to_string(type, value))
  end

  # A value of another class than its type raises TypeError, an Array of
  # another length than a tuple's ArgumentError, and a variant the enum
  # lacks, or one given in the other form, ArgumentError.
  def test_a_value_that_does_not_fit_the_type_raises
    assert_raises(TypeError) { Se.to_string(CONFIG, { name: "a", port: 1 }) }
    assert_raises(TypeError) { Se.to_string(CONFIG, Config.new(name: :a, port: 1)) }
    assert_raises(TypeError) { Se.to_string(CONFIG, Config.new(name: "a", port: 1.0)) }
    assert_raises(TypeError) { Se.to_string([:map, :string, :unit], { "a" => 1 }) }
    assert_raises(TypeError) { Se.to_string([:map, :string, :bool], { "a" => nil }) }
    assert_raises(ArgumentError) { Se.to_string([:tuple, :u8, :u8], [1]) }
    assert_raises(ArgumentError) { Se.to_string(COMMAND, :sideways) }
    assert_raises(ArgumentError) { Se.to_string(COMMAND, :down) }
    assert_raises(ArgumentError) { Se.to_string(COMMAND, { right: nil }) }
    assert_raises(ArgumentError) { Se.to_string(COMMAND, { down: 1, right: nil }) }
    assert_raises(TypeError) { Se.to_string(COMMAND, "right") }
  end

  # A value that holds itself raises ArgumentError, naming what it holds.
  def test_a_cycle_raises_argument_error
    list = []
    list << list
    error = assert_raises(ArgumentError) { Se.to_string([:seq, :any], list) }

    assert_equal "cycle: Array holds Array", error.message
  end

  # `:any` is Ruby's data, as Se takes it without a type.
  def test_any_is_rubys_data
    assert_equal Se.to_string({ "a" => [1, 2] }), Se.to_string(:any, { "a" => [1, 2] })
    assert_equal "key{\nb 1\n}\n", Se.to_string([:map, :string, :any], { "key" => { "b" => 1 } })
  end

  Spread = Data.define(:"\#@port", :"#args")

  # Inside a node, a struct variant's `#@name` is a property of the node
  # that holds it, and `#args` the arguments of a node the crate then drops
  # (src/se.rs:800-842); `#args` takes a sequence alone (src/se.rs:1505-1600).
  def test_special_names_of_a_struct_variant_inside_a_node
    type = [:struct, Commanded, { command: [:enum, "Spreading", { go: [:struct, Spread, { '#@port': :u16, "#args": [:seq, :u8] }] }] }]

    assert_equal "command port=80{\ngo{\n    }\n}\n", Se.to_string(type, Commanded.new(command: { go: Spread.new(80, [1, 2]) }))
    bytes = [:struct, Commanded, { command: [:struct, Spread, { '#@port': :u16, "#args": :bytes }] }]

    assert_equal "bytes cannot be represented as KDL arguments",
      assert_raises(Se::Error) { Se.to_string(bytes, Commanded.new(command: Spread.new(80, "ab"))) }.message
  end
end
