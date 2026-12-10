# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Ferro::Kdl::De.from_str with a type: kdl's `de::from_str::<T>` (kdl 6.7.1
# src/de.rs:395) for the type a Ruby caller describes in serde's data model.
# Most tests port the crate's own (src/de.rs:1523-2227) and its module's
# examples (:33-200), with a Data class for each derived struct, and the
# rest reach each of the crate's deserializer methods a Rust type reaches.
class TestDeTyped < Minitest::Test
  include KdlSuite

  De = Ferro::Kdl::De

  Config = Data.define(:name, :port)
  Server = Data.define(:host, :port)
  Holder = Data.define(:server)
  Values = Data.define(:values)
  Routes = Data.define(:route)
  Flags = Data.define(:enabled, :disabled, :nothing)
  Named = Data.define(:name)
  Ratio = Data.define(:ratio)
  Colored = Data.define(:color)
  Root = Data.define(:level1)
  Level1 = Data.define(:level2)
  Level2 = Data.define(:value)
  Item = Data.define(:name)
  Items = Data.define(:item)
  Listed = Data.define(:items)
  Hosted = Data.define(:host, :port, :routes)
  Paths = Data.define(:path)
  Empty = Data.define
  Ported = Data.define(:port)
  Widths = Data.define(:a, :b, :c, :d, :e, :f, :g, :h)
  Active = Data.define(:host, :active)
  Commanded = Data.define(:command)
  Flagged = Data.define(:name, :port, :active)
  Props = Data.define(:"\#@host", :"\#@port")
  Renamed = Data.define(:"#type", :"#0#type", :"#0", :"\#@port#type", :"\#@port", :"#args")
  All = Data.define(:"\#@name", :"#args")
  Rest = Data.define(:"#0", :"#rest")
  Ports = Data.define(:"\#@host", :"#args")
  Positions = Data.define(:"#name", :"#0", :"#1")
  Annotated = Data.define(:"#type", :"#0#type", :"\#@port#type")
  First = Data.define(:"#0")

  SERVER = [:struct, Server, { host: :string, port: :u16 }].freeze
  COLOR = [:enum, "Color", { Red: :unit, Green: :unit, Blue: :unit }].freeze

  # simple_struct (src/de.rs:1528-1548), and the module's first example
  # (:33-50) with a flag.
  # Each of these types holds itself, and kdl reads each document to an
  # end, measured in a Rust program with kdl 6.7.1 and serde_derive
  # (setdef/Ferro#273): `Neg { Lit 1 }` into `enum Expr { Neg(Box<Expr>),
  # Lit(i64) }` as `Neg(Lit(1))`, `A { B }` into `enum Wrapped
  # { A(Option<Box<Wrapped>>), B }` as `A(Some(B))`, and an empty document
  # into `struct Looped(Option<Box<Looped>>)` as `Looped(None)`.
  def test_a_type_that_holds_itself_reads_what_kdl_reads
    expr = [:enum, "Expr", expr_variants = {}]
    expr_variants[:Neg] = [:newtype, expr]
    expr_variants[:Lit] = [:newtype, :i64]
    wrapped = [:enum, "Wrapped", wrapped_variants = {}]
    wrapped_variants[:A] = [:newtype, [:option, wrapped]]
    wrapped_variants[:B] = :unit
    looped = [:newtype_struct, "Looped"]
    looped << [:option, looped]

    assert_equal({ Neg: { Lit: 1 } }, De.from_str(expr, "Neg { Lit 1 }"))
    assert_equal({ A: :B }, De.from_str(wrapped, "A { B }"))
    assert_nil De.from_str(looped, "")
  end

  def test_a_document_reads_into_a_struct
    assert_equal Config.new(name: "my-app", port: 8080),
      De.from_str([:struct, Config, { name: :string, port: :u16 }], %(name "my-app"\nport 8080\n))
    assert_equal Flagged.new(name: "my-app", port: 8080, active: true),
      De.from_str([:struct, Flagged, { name: :string, port: :u16, active: :bool }], "name my-app\nport 8080\nactive")
  end

  # nested_struct and node_with_properties (src/de.rs:1563-1617): a node's
  # children and its properties read alike into a struct.
  def test_children_and_properties_read_into_a_nested_struct
    type = [:struct, Holder, { server: SERVER }]
    expected = Holder.new(server: Server.new(host: "localhost", port: 8080))

    assert_equal expected, De.from_str(type, %(server {\n    host "localhost"\n    port 8080\n}\n))
    assert_equal expected, De.from_str(type, 'server host="localhost" port=8080')
  end

  # sequence_of_args and repeated_nodes_as_seq (src/de.rs:1619-1660).
  def test_arguments_and_repeated_nodes_read_into_a_sequence
    assert_equal Values.new(values: [1, 2, 3]), De.from_str([:struct, Values, { values: [:seq, :i32] }], "values 1 2 3")
    assert_equal Routes.new(route: %w[/api/users /api/posts]),
      De.from_str([:struct, Routes, { route: [:seq, :string] }], %(route "/api/users"\nroute "/api/posts"))
  end

  # boolean_and_null and option_some (src/de.rs:1662-1701).
  def test_booleans_null_and_options
    type = [:struct, Flags, { enabled: :bool, disabled: :bool, nothing: [:option, :string] }]

    assert_equal Flags.new(enabled: true, disabled: false, nothing: nil),
      De.from_str(type, "enabled #true\ndisabled #false\nnothing #null")
    assert_equal Named.new(name: "hello"), De.from_str([:struct, Named, { name: [:option, :string] }], 'name "hello"')
  end

  # float_values (src/de.rs:1703-1714).
  def test_a_float
    assert_in_delta 3.14, De.from_str([:struct, Ratio, { ratio: :f64 }], "ratio 3.14").ratio
  end

  # enum_unit_variant (src/de.rs:1716-1733): a unit variant is its Symbol.
  def test_a_string_reads_as_a_unit_variant
    assert_equal Colored.new(color: :Red), De.from_str([:struct, Colored, { color: COLOR }], 'color "Red"')
  end

  # deeply_nested (src/de.rs:1735-1768).
  def test_structs_nest
    type = [:struct, Root, { level1: [:struct, Level1, { level2: [:struct, Level2, { value: :i32 }] }] }]

    assert_equal Root.new(level1: Level1.new(level2: Level2.new(value: 42))),
      De.from_str(type, "level1 {\n    level2 {\n        value 42\n    }\n}\n")
  end

  # children_as_seq and mixed_props_and_children (src/de.rs:1770-1856).
  def test_children_read_as_a_sequence_beside_properties
    items = [:struct, Listed, { items: [:struct, Items, { item: [:seq, [:struct, Item, { name: :string }]] }] }]

    assert_equal Listed.new(items: Items.new(item: [Item.new(name: "a"), Item.new(name: "b")])),
      De.from_str(items, %(items {\n    item {\n        name "a"\n    }\n    item {\n        name "b"\n    }\n}\n))
    hosted = [
      :struct,
      Holder,
      { server: [:struct, Hosted, { host: :string, port: :u16, routes: [:struct, Paths, { path: [:seq, :string] }] }] },
]

    assert_equal Holder.new(server: Hosted.new(host: "localhost", port: 8080, routes: Paths.new(path: %w[/a /b]))),
      De.from_str(hosted, %(server host="localhost" port=8080 {\n    routes {\n        path "/a"\n        path "/b"\n    }\n}\n))
  end

  # empty_document and hashmap (src/de.rs:1858-1880).
  def test_an_empty_struct_and_a_map
    assert_equal Empty.new, De.from_str([:struct, Empty, {}], "")
    assert_equal({ "alpha" => 1, "beta" => 2, "gamma" => 3 },
      De.from_str([:map, :string, :i32], "alpha 1\nbeta 2\ngamma 3\n"))
  end

  # newtype_struct (src/de.rs:1882-1894): a newtype struct is the value it
  # wraps.
  def test_a_newtype_struct_is_its_value
    assert_equal Ported.new(port: 8080),
      De.from_str([:struct, Ported, { port: [:newtype_struct, "Port", :u16] }], "port 8080")
  end

  # integer_types (src/de.rs:1896-1936).
  def test_every_integer_width
    type = [:struct, Widths, { a: :i8, b: :i16, c: :i32, d: :i64, e: :u8, f: :u16, g: :u32, h: :u64 }]

    assert_equal Widths.new(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8),
      De.from_str(type, "a 1\nb 2\nc 3\nd 4\ne 5\nf 6\ng 7\nh 8\n")
  end

  # rename_props (src/de.rs:1938-1964): `#@name` takes a property. In Ruby a
  # name with `#@` is written in single quotes, since `"#@port"` would
  # interpolate the instance variable `@port`.
  def test_hash_at_names_take_properties
    type = [:struct, Holder, { server: [:struct, Props, { '#@host': :string, '#@port': :u16 }] }]

    assert_equal Holder.new(server: Props.new("localhost", 8080)), De.from_str(type, "server host=localhost port=8080")
  end

  # rename_args (src/de.rs:1966-2010): `#type`, `#0#type`, `#@port#type`,
  # `#0`, `#@port`, and `#args`.
  def test_hash_names_take_arguments_annotations_and_all_arguments
    kind = [:enum, "HostType", { "ip-addr": :unit, hostname: :unit }]
    type = [
      :struct,
      Holder,
      {
server: [
  :struct,
  Renamed,
  {
  "#type": :string,
  "#0#type": kind,
  "#0": :string,
  '#@port#type': :string,
  '#@port': :u16,
  "#args": [:seq, :string],
  },
],
},
]

    read = De.from_str(type, "(linux-debian-arm64)server (hostname)localhost port=(number)8080 remote")

    assert_equal ["linux-debian-arm64", :hostname, "localhost", "number", 8080, %w[localhost remote]],
      read.server.to_h.values
  end

  # rename_all_args, rename_rest_args, and rename_children_args
  # (src/de.rs:2012-2085): `#args` takes every argument, and `#rest` those no
  # `#n` takes.
  def test_args_and_rest
    assert_equal %w[--verbose --output result.txt],
      De.from_str([:struct, Commanded, { command: [:struct, All, { '#@name': :string, "#args": [:seq, :string] }] }],
        "command name=run --verbose --output result.txt").command.public_send(:"#args")
    command = De.from_str([:struct, Commanded, { command: [:struct, Rest, { "#0": :string, "#rest": [:seq, :string] }] }],
      "command run --verbose --output result.txt").command

    assert_equal ["run", %w[--verbose --output result.txt]], command.to_h.values

    assert_equal [8080, 8081, 8082],
      De.from_str([:struct, Holder, { server: [:struct, Ports, { '#@host': :string, "#args": [:seq, :u16] }] }],
        "server host=localhost 8080 8081 8082").server.public_send(:"#args")
  end

  # The module's example for `#0` and `#1` (src/de.rs:56-83), and for
  # `#name`, which the crate looks up beside `#type` (:1141-1150).
  def test_arguments_by_position_and_the_nodes_name
    assert_equal ["server", "my-app", 8080],
      De.from_str([:struct, Holder, { server: [:struct, Positions, { "#name": :string, "#0": :string, "#1": :u16 }] }],
        "server my-app 8080").server.to_h.values
  end

  # bool_flag_children (src/de.rs:2087-2150): a field with no node is
  # `false`, since the crate hands a missing field it names as `false`.
  def test_a_missing_child_is_false
    type = [:struct, Holder, { server: [:struct, Active, { host: :string, active: :bool }] }]

    ["server host=localhost { active }", "server host=localhost active=#true"].each do |text|
      assert_equal Active.new(host: "localhost", active: true), De.from_str(type, text).server
    end
    ["server host=localhost", "server host=localhost { }"].each do |text|
      assert_equal Active.new(host: "localhost", active: false), De.from_str(type, text).server
    end
  end

  # error_span_and_diagnostic (src/de.rs:2183-2226): a value the type
  # refuses raises with the crate's span and label.
  def test_a_refused_value_raises_with_the_crates_span_and_label
    error = assert_raises(De::Error) { De.from_str([:struct, Ported, { port: :u16 }], "port nope") }

    assert_equal 'invalid type: string "nope", expected u16', error.message
    assert_equal "nope", "port nope".byteslice(error.span)
    assert_equal "while deserializing this KDL value", error.labels.first[:label]
    assert_equal error.span, error.diagnostic.span
    assert_equal "while deserializing this KDL value", error.diagnostic.label
  end

  # The module's `#type` example (src/de.rs:162-199): an annotation reads
  # into an enum.
  def test_an_annotation_reads_into_an_enum
    kind = [:enum, "ServerKind", { big: :unit, small: :unit }]
    type = [:struct, Holder, { server: [:struct, Annotated, { "#type": kind, "#0#type": :string, '#@port#type': :string }] }]

    assert_equal [:big, "cool", "internal"],
      De.from_str(type, "(big)server (cool)my-app port=(internal)8080").server.to_h.values
  end

  # A struct skips a field it has no name for, as serde's derive does
  # without `deny_unknown_fields`, and a field the input lacks is `nil` for
  # an option and serde's `missing_field` error for any other type
  # (serde_derive 1.0.229 src/de/struct_.rs:199-330). The crate names a
  # missing child itself, so a field the input lacks is one at the top, or
  # a special name.
  def test_unknown_fields_are_skipped_and_missing_ones_raise
    assert_equal Ported.new(port: 1), De.from_str([:struct, Ported, { port: :u16 }], "port 1\nhost x")
    assert_equal Ported.new(port: nil), De.from_str([:struct, Ported, { port: [:option, :u16] }], "")
    error = assert_raises(De::Error) { De.from_str([:struct, Ported, { port: :u16 }], "") }

    assert_equal "missing field `port`", error.message
    error = assert_raises(De::Error) { De.from_str([:struct, Holder, { server: [:struct, First, { "#0": :u16 }] }], "server a=1") }

    assert_equal "missing field `#0`", error.message
  end

  Shaped = Data.define(:shape)
  Shapes = Data.define(:shapes)
  Up = Data.define(:"how-high")
  Pair = Data.define(:pair)
  Marked = Data.define(:mark)
  Marker = Data.define
  Point = Data.define(:x, :y)
  Spread = Data.define(:"#args")
  Spreading = Data.define(:server)
  Letter = Data.define(:letter)
  Flag = Data.define(:a)

  SHAPE = [
    :enum,
    "Shape",
    { circle: [:newtype, :f64], left: [:tuple, :i32, :i32], up: [:struct, Up, { "how-high": :u64 }], dot: :unit },
].freeze

  # NodeDeserializer::deserialize_bool refuses a node that is not a flag or
  # one value, with the node's span (src/de.rs:796-809).
  def test_a_bool_from_a_node_of_several_values_raises_the_crates_error
    error = assert_raises(De::Error) { De.from_str([:struct, Flag, { a: :bool }], "a 1 2") }

    assert_equal "expected a boolean value", error.message
    assert_equal "a 1 2", "a 1 2".byteslice(error.span)
    assert_equal "while deserializing this KDL node", error.diagnostic.label
  end

  # The crate's enum paths for a node (src/de.rs:958-1001): a string is a
  # unit variant, one child names the variant, one property does, and
  # otherwise the node's own name does.
  def test_an_enum_reads_from_a_string_a_child_a_property_or_the_nodes_name
    type = [:struct, Shaped, { shape: SHAPE }]

    assert_equal({ circle: 1.5 }, De.from_str(type, "shape { circle 1.5; }").shape)
    assert_equal({ circle: 1.5 }, De.from_str(type, "shape circle=1.5").shape)
    assert_equal :dot, De.from_str(type, 'shape "dot"').shape
    shapes = De.from_str([:struct, Shapes, { shapes: [:seq, SHAPE] }], "shapes { circle 1.5; left 1 2; up 0 how-high=3; dot; }")

    assert_equal [{ circle: 1.5 }, { left: [1, 2] }, { up: Up.new(3) }, :dot], shapes.shapes
    # A node with one property and nothing else names its variant by the
    # property, so `up how-high=3` asks for a variant `how-high`.
    assert_equal "unknown variant `how-high`, expected one of `circle`, `left`, `up`, `dot`",
      assert_raises(De::Error) { De.from_str([:struct, Shapes, { shapes: [:seq, SHAPE] }], "shapes { up how-high=3; }") }.message
  end

  # A property names a newtype variant alone (src/de.rs:1442-1520).
  def test_a_property_refuses_tuple_and_struct_variants_with_the_crates_error
    type = [:struct, Shaped, { shape: SHAPE }]

    assert_equal "tuple variants not supported from KDL properties",
      assert_raises(De::Error) { De.from_str(type, "shape left=1") }.message
    error = assert_raises(De::Error) { De.from_str(type, "shape up=1") }

    assert_equal "struct variants not supported from KDL properties", error.message
    assert_equal "while deserializing this KDL property", error.diagnostic.label
  end

  # ValueDeserializer::deserialize_enum takes a string alone
  # (src/de.rs:530-541).
  def test_a_value_that_is_not_a_string_is_no_variant
    error = assert_raises(De::Error) { De.from_str([:struct, Holder, { server: [:struct, Colored, { color: COLOR }] }], "server color=1") }

    assert_equal "expected a string for unit enum variant", error.message
  end

  # DocumentDeserializer::deserialize_enum reads a document of one node
  # (src/de.rs:601-622).
  def test_a_document_of_one_node_is_a_variant
    assert_equal({ circle: 2.0 }, De.from_str(SHAPE, "circle 2.0"))
    error = assert_raises(De::Error) {
      De.from_str(SHAPE, "circle 2.0
dot")
    }

    assert_equal "expected exactly one node for enum deserialization", error.message
  end

  # serde's derive names the variants an enum has (serde_derive 1.0.229
  # src/de/identifier.rs:263), and the crate adds the value's span.
  def test_an_unknown_variant_raises_serdes_error_with_the_crates_span
    error = assert_raises(De::Error) { De.from_str([:struct, Colored, { color: COLOR }], 'color "Purple"') }

    assert_equal "unknown variant `Purple`, expected one of `Red`, `Green`, `Blue`", error.message
    assert_equal '"Purple"', 'color "Purple"'.byteslice(error.span)
    assert_equal "while deserializing this enum variant", error.diagnostic.label
  end

  # A tuple and a tuple struct read a node's arguments, and say how many
  # they expected as serde's impls and serde's derive do.
  def test_tuples_read_arguments_and_count_them
    assert_equal Pair.new(pair: [1, 2]), De.from_str([:struct, Pair, { pair: [:tuple, :i32, :i32] }], "pair 1 2")
    assert_equal "invalid length 1, expected a tuple of size 2",
      assert_raises(De::Error) { De.from_str([:struct, Pair, { pair: [:tuple, :i32, :i32] }], "pair 1 x=1") }.message
    point = [:struct, Pair, { pair: [:tuple_struct, "Point", :i32, :i32] }]

    assert_equal [3, 4], De.from_str(point, "pair 3 4").pair
    assert_equal "invalid length 1, expected tuple struct Point with 2 elements",
      assert_raises(De::Error) { De.from_str(point, "pair 3 x=1") }.message
  end

  # A struct reads a sequence of values in order, as serde's derive does,
  # where the crate hands it one: `#args` as a struct.
  def test_a_struct_reads_a_sequence_in_order
    type = [:struct, Spreading, { server: [:struct, Spread, { "#args": [:struct, Point, { x: :i32, y: :i32 }] }] }]

    assert_equal Point.new(x: 1, y: 2), De.from_str(type, "server 1 2").server.public_send(:"#args")
    assert_equal "invalid length 1, expected struct Point with 2 elements",
      assert_raises(De::Error) { De.from_str(type, "server 1") }.message
  end

  # The unit, a unit struct, and `IgnoredAny` read a node as serde's unit.
  def test_unit_kinds_read_a_flag
    assert_nil De.from_str([:struct, Flag, { a: :unit }], "a").a
    assert_nil De.from_str([:struct, Flag, { a: :ignored_any }], "a 1 2 { b; }").a
    assert_equal Marker.new, De.from_str([:struct, Marked, { mark: [:unit_struct, Marker] }], "mark").mark
  end

  # The crate hands a struct a property twice where a node repeats it, and
  # serde's derive refuses the second.
  def test_a_repeated_property_is_a_duplicate_field
    error = assert_raises(De::Error) { De.from_str([:struct, Holder, { server: [:struct, Ported, { port: :u16 }] }], "server port=1 port=2") }

    assert_equal "duplicate field `port`", error.message
  end

  # A map's key reads as its type does: an enum's unit variant from the
  # name of a node.
  def test_a_maps_keys_read_as_their_type
    assert_equal({ Red: 1, Blue: 2 }, De.from_str([:map, COLOR, :i32], "Red 1\nBlue 2"))
  end

  # A document reads as a sequence of its nodes, and as `None` where it has
  # none (src/de.rs:577-592).
  def test_a_document_as_a_sequence_and_an_option
    assert_equal [1, 2], De.from_str([:seq, :i32], "- 1\n- 2")
    assert_nil De.from_str([:option, [:map, :string, :i32]], "")
    assert_equal({ "a" => 1 }, De.from_str([:option, [:map, :string, :i32]], "a 1"))
  end

  # serde's impls for each scalar read what the crate hands them, and refuse
  # what does not fit the Rust type.
  def test_scalars_read_as_serdes_impls_do
    assert_equal "x", De.from_str([:struct, Letter, { letter: :char }], 'letter "x"').letter
    assert_equal 'invalid value: string "xy", expected a character',
      assert_raises(De::Error) { De.from_str([:struct, Letter, { letter: :char }], 'letter "xy"') }.message
    assert_equal 2 ** 64, De.from_str([:struct, Flag, { a: :i128 }], "a #{2 ** 64}").a
    assert_equal 2 ** 100, De.from_str([:struct, Flag, { a: :u128 }], "a #{2 ** 100}").a
    assert_equal 1.100000023841858, De.from_str([:struct, Flag, { a: :f32 }], "a 1.1").a
    assert_equal "invalid value: integer `300`, expected u8",
      assert_raises(De::Error) { De.from_str([:struct, Flag, { a: :u8 }], "a 300") }.message
  end

  # kdl's integers are an `i128` at most, so a `u128` reads as far as
  # (2 ** 127) - 1. serde refuses a negative one as it does for any unsigned
  # type, and kdl's parse refuses one past an `i128`.
  def test_a_u128_reads_as_far_as_an_i128_goes
    read = -> (text) { De.from_str([:struct, Flag, { a: :u128 }], "a #{text}").a }

    assert_equal 0, read.(0)
    assert_equal (2 ** 127) - 1, read.((2 ** 127) - 1)
    assert_equal "invalid value: integer `-1`, expected u128", assert_raises(De::Error) { read.(-1) }.message
    [2 ** 127, 2 ** 128].each do |past|
      assert_equal "Failed to parse KDL document", assert_raises(De::Error) { read.(past) }.message
    end
  end

  # `:any` is Ruby's data, as De.from_str answers it without a type.
  def test_any_is_rubys_data
    assert_equal({ "a" => [1, 2] }, De.from_str(:any, "a 1 2"))
    assert_equal Flag.new(a: { "b" => true }), De.from_str([:struct, Flag, { a: :any }], "a { b; }")
  end

  # A struct is made by sending its class `new` with the values built for
  # it, which must wait where the garbage collector looks while `new`
  # allocates. In a Rust Vec, which it does not read, a collection there
  # freed the values and gave their slots to later structs, which made the
  # chain a cycle (on Windows, at 37,748 levels, the walk of a read never
  # ended). Collecting at every allocation reaches it at 20 levels.
  def test_structs_survive_a_collection_while_they_are_made
    depth = in_child(<<~RUBY)
      Link = Data.define(:a)
      link = [:struct, Link, fields = {}]
      fields[:a] = [:option, link]
      GC.stress = true
      data = Ferro::Kdl::De.from_str(link, ("a {" * 20) + ("}" * 20))
      GC.stress = false
      seen = {}.compare_by_identity
      depth = 0
      while data.a && !seen[data]
        seen[data] = true
        data = data.a
        depth += 1
      end
      depth
    RUBY

    assert_equal 20, depth
  end
end
