# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# Ferro::Kdl::De.from_str, kdl's `de::from_str` (kdl 6.7.1 src/de.rs:395)
# through its self-describing path, `deserialize_any`, at Ruby's data. What
# each shape becomes is what the crate's `DocumentDeserializer` (:572),
# `NodeDeserializer` (:767), and `ValueDeserializer` (:498) hand a visitor
# that takes whatever they give.
class TestDe < Minitest::Test
  include KdlSuite

  De = Ferro::Kdl::De

  # A document is a Hash of its node names, in the order each name first
  # appears (src/de.rs:672-690).
  def test_a_document_is_a_hash_of_its_node_names_in_first_seen_order
    data = De.from_str("b 1\na 2\n")

    assert_equal({ "b" => 1, "a" => 2 }, data)
    assert_equal %w[b a], data.keys
  end

  def test_an_empty_document_is_an_empty_hash
    assert_equal({}, De.from_str(""))
    assert_equal({}, De.from_str("// only a comment\n"))
  end

  # A node with no entries and no children is a flag (src/de.rs:768-771).
  def test_a_node_with_nothing_is_true
    assert_equal({ "active" => true }, De.from_str("active"))
  end

  # A node with one argument and nothing else is that argument
  # (src/de.rs:772-776), each value by its variant (src/de.rs:498-513).
  def test_a_node_with_one_argument_is_that_value
    data = De.from_str(<<~KDL)
      text "my-app"
      bare my-app
      integer 8080
      float 1.5
      yes #true
      no #false
      nothing #null
    KDL

    assert_equal({
"text" => "my-app",
"bare" => "my-app",
"integer" => 8080,
"float" => 1.5,
"yes" => true,
"no" => false,
"nothing" => nil,
}, data)
  end

  # Only positional arguments, two or more, are an Array of them
  # (src/de.rs:782-788).
  def test_a_node_with_several_arguments_is_an_array
    assert_equal({ "values" => [1, "two", 3.0, false, nil] }, De.from_str("values 1 two 3.0 #false #null"))
  end

  # Properties are a Hash of their names (src/de.rs:790-791, :1185-1203).
  def test_a_node_with_properties_is_a_hash
    data = De.from_str('server host="localhost" port=8080')

    assert_equal({ "server" => { "host" => "localhost", "port" => 8080 } }, data)
  end

  # With no struct fields to ask for them, a node's map leaves its
  # arguments out (src/de.rs:1151-1183 runs only for a struct).
  def test_arguments_beside_properties_or_children_are_left_out
    data = De.from_str("node 1 2 key=3\nparent 1 { child 2 }\nempty 1 {}")

    assert_equal({ "node" => { "key" => 3 }, "parent" => { "child" => 2 }, "empty" => {} }, data)
  end

  # Children are a Hash of their names (src/de.rs:1205-1226).
  def test_a_node_with_children_is_a_hash
    data = De.from_str(<<~KDL)
      server {
          host "localhost"
          port 8080
      }
    KDL

    assert_equal({ "server" => { "host" => "localhost", "port" => 8080 } }, data)
  end

  # Children in braces make a map even when there are none, so an empty
  # block is an empty Hash and not a flag (src/de.rs:759-761).
  def test_an_empty_children_block_is_an_empty_hash
    assert_equal({ "a" => {} }, De.from_str("a {}"))
  end

  # Properties come first, then children, in one Hash (src/de.rs:1185-1226).
  def test_properties_and_children_merge_properties_first
    data = De.from_str('server port=8080 { host "localhost" }')

    assert_equal({ "server" => { "port" => 8080, "host" => "localhost" } }, data)
    assert_equal %w[port host], data["server"].keys
  end

  # Nodes that share a name are an Array of what each is, at the top
  # (src/de.rs:707-726) and among children (src/de.rs:1218-1224).
  def test_repeated_node_names_are_an_array
    data = De.from_str("a 1\nb 2\na 3 4\nparent { item x; other; item y }")

    assert_equal({ "a" => [1, [3, 4]], "b" => 2, "parent" => { "item" => %w[x y], "other" => true } }, data)
    assert_equal %w[a b parent], data.keys
    assert_equal %w[item other], data["parent"].keys
  end

  # kdl keeps every property of a repeated name (src/lib.rs:121-124) and
  # hands the map each in turn, and a property and a child can share a name.
  # Each later one replaces the earlier, as Rust's HashMap and BTreeMap
  # take a repeated key, and as KdlNode#get answers the last property.
  def test_a_repeated_key_in_one_map_keeps_the_last_value
    assert_equal({ "n" => { "a" => 2 } }, De.from_str("n a=1 a=2"))
    assert_equal({ "n" => { "a" => "child" } }, De.from_str("n a=1 { a child }"))
  end

  # The self-describing path reads no type annotation (src/de.rs:498-513,
  # :767-792); only a struct's `#type` field asks for one.
  def test_type_annotations_are_left_out
    assert_equal({ "n" => 1, "p" => { "k" => 2 }, "s" => "x" }, De.from_str("(t)n (u)1\np k=(v)2\ns (i)x"))
  end

  # The crate's special field names, `#0`, `#args`, `#rest`, `#name`,
  # `#type`, and `#@prop`, mean something only to a struct's field list
  # (src/de.rs:1141-1203), which no Ruby value supplies, so a property
  # spelled that way is a key like any other.
  def test_special_field_names_are_only_keys
    data = De.from_str('n "#0"=1 "#args"=2 "#name"=3 "#@k"=4 { "#type" 5 }')

    assert_equal({ "n" => { "#0" => 1, "#args" => 2, "#name" => 3, '#@k' => 4, "#type" => 5 } }, data)
  end

  # A KDL integer is 128 bits (KdlValue::Integer). kdl gives one that fits
  # an i64 as an i64, one that fits a u64 as a u64, and any other as an
  # i128 (src/de.rs:501-509), and each is the Integer of that value.
  def test_integers_keep_their_value_across_every_width
    values = [
      (2 ** 63) - 1, 2 ** 63, (2 ** 64) - 1, 2 ** 64, -(2 ** 63), -(2 ** 63) - 1, (2 ** 127) - 1, 1 - (2 ** 127)
    ]
    data = De.from_str(values.each_with_index.map { |value, index| "i#{index} #{value}" }.join("\n"))

    assert_equal values, data.values
    data.each_value { |value| assert_kind_of ::Integer, value }
  end

  def test_integers_in_other_bases_are_their_value
    assert_equal({ "hex" => 255, "octal" => 8, "binary" => 5, "under" => 1_000 },
      De.from_str("hex 0xff\noctal 0o10\nbinary 0b101\nunder 1_000"))
  end

  # An integer beyond i128 is not a KDL value kdl reads, so the parse fails,
  # and kdl 6.7.1 does not read i128::MIN itself either.
  def test_an_integer_beyond_128_bits_fails_to_parse
    assert_raises(De::Error) { De.from_str("n #{2 ** 127}") }
    assert_raises(De::Error) { De.from_str("n #{-(2 ** 127)}") }
  end

  def test_floats_keep_their_value_and_the_keywords
    data = De.from_str("f 1.5e3\npositive #inf\nnegative #-inf\nnot-a-number #nan")

    assert_in_delta 1500.0, data["f"]
    assert_equal Float::INFINITY, data["positive"]
    assert_equal(-Float::INFINITY, data["negative"])
    assert_predicate data["not-a-number"], :nan?
  end

  # Strings come back new and unfrozen in UTF-8, as the crate's owned value
  # is the caller's; the Hashes and Arrays are the caller's to change too.
  def test_strings_and_containers_are_new_and_unfrozen
    data = De.from_str("s \"Best🎊est\"\nraw #\"a\\b\"#\nlist a b")

    assert_equal "Best🎊est", data["s"]
    assert_equal Encoding::UTF_8, data["s"].encoding
    assert_equal "a\\b", data["raw"]
    refute_predicate data["s"], :frozen?
    refute_predicate data, :frozen?
    refute_predicate data["list"], :frozen?
  end

  def test_text_converts_as_a_parse_converts_it
    assert_equal({ "n" => "é" }, De.from_str("n é".encode(Encoding::ISO_8859_1)))
    assert_raises(TypeError) { De.from_str(nil) }
    assert_raises(EncodingError) { De.from_str("n \xFF".b.force_encoding(Encoding::UTF_8)) }
  end

  # kdl's own tests (src/de.rs:1541-2228) that a self-describing visitor
  # can take: their documents, and what each becomes as Ruby's data.
  def test_the_crates_own_documents
    {
      "name \"my-app\"\nport 8080\n" => { "name" => "my-app", "port" => 8080 },
      "server {\n    host \"localhost\"\n    port 8080\n}\n" => { "server" => { "host" => "localhost", "port" => 8080 } },
      'server host="localhost" port=8080' => { "server" => { "host" => "localhost", "port" => 8080 } },
      "values 1 2 3" => { "values" => [1, 2, 3] },
      "route \"/api/users\"\nroute \"/api/posts\"\nroute \"/api/comments\"\n" =>
        { "route" => ["/api/users", "/api/posts", "/api/comments"] },
      "enabled #true\ndisabled #false\nnothing #null\n" => { "enabled" => true, "disabled" => false, "nothing" => nil },
      'name "hello"' => { "name" => "hello" },
      "ratio 3.14" => { "ratio" => 3.14 },
      'color "Red"' => { "color" => "Red" },
      "level1 {\n    level2 {\n        value 42\n    }\n}\n" => { "level1" => { "level2" => { "value" => 42 } } },
      "items {\n    item {\n        name \"a\"\n    }\n    item {\n        name \"b\"\n    }\n}\n" =>
        { "items" => { "item" => [{ "name" => "a" }, { "name" => "b" }] } },
      "server host=\"localhost\" port=8080 {\n    routes {\n        path \"/a\"\n        path \"/b\"\n    }\n}\n" =>
        { "server" => { "host" => "localhost", "port" => 8080, "routes" => { "path" => ["/a", "/b"] } } },
      "" => {},
      "alpha 1\nbeta 2\ngamma 3\n" => { "alpha" => 1, "beta" => 2, "gamma" => 3 },
      "port 8080" => { "port" => 8080 },
      "a 1\nb 2\nc 3\nd 4\ne 5\nf 6\ng 7\nh 8\n" => ("a".."h").zip(1..8).to_h,
      "server host=localhost { active }" => { "server" => { "host" => "localhost", "active" => true } },
      "server host=localhost active=#true" => { "server" => { "host" => "localhost", "active" => true } },
      "server host=localhost" => { "server" => { "host" => "localhost" } },
      "server host=localhost { }" => { "server" => { "host" => "localhost" } },
      "port nope" => { "port" => "nope" },
    }.each do |text, expected|
      assert_equal expected, De.from_str(text), text
    end
  end
end

# Ferro::Kdl::De::Error, kdl's `de::Error` (kdl 6.7.1 src/de.rs:213-334).
class TestDeError < Minitest::Test
  include KdlSuite

  De = Ferro::Kdl::De

  # Parse "foo 1.", whose diagnostic TestErrorDebug pins.
  FLOAT_DIAGNOSTIC = <<~DEBUG.chomp
    KdlDiagnostic { input: "foo 1.", span: SourceSpan { offset: SourceOffset(4), length: 2 }, message: Some("Non-digit character found after the '.' of a float"), label: Some("not float"), help: None, severity: Error }
  DEBUG

  FLOAT_ERROR = <<~DEBUG.chomp
    Error { msg: "Failed to parse KDL document", input: Some("foo 1."), span: Some(SourceSpan { offset: SourceOffset(4), length: 2 }), label: Some("not float"), diagnostics: [#{FLOAT_DIAGNOSTIC}] }
  DEBUG

  private def parse_error(text)
    KdlDocument.parse(text)
  rescue Kdl::KdlError => error
    error
  end

  # Text that is not KDL raises the crate's `de::Error`, made from the
  # `KdlError` of the parse (src/de.rs:321-334): its message is the
  # KdlError's, and its span and diagnostic are the first diagnostic's.
  def test_text_that_is_not_kdl_raises_the_error_of_its_parse
    error = assert_raises(De::Error) { De.from_str("foo 1.") }
    parsed = parse_error("foo 1.")

    assert_equal "Failed to parse KDL document", error.message
    assert_equal 4...6, error.span
    assert_equal parsed.diagnostics.first, error.diagnostic
    assert_equal FLOAT_ERROR, error.debug
    refute_kind_of Kdl::KdlError, error
    assert_kind_of StandardError, error
  end

  # The first diagnostic is the one the error keeps, whatever follows it.
  def test_an_error_keeps_the_first_of_several_diagnostics
    text = "a \"b\\q\nc\""
    error = assert_raises(De::Error) { De.from_str(text) }
    parsed = parse_error(text)

    assert_operator parsed.diagnostics.size, :>, 1
    assert_equal parsed.diagnostics.first, error.diagnostic
    assert_equal parsed.diagnostics.first.span, error.span
    assert_equal 3, error.debug.scan("KdlDiagnostic {").size
  end

  # `From<KdlError>` (src/de.rs:321-334).
  def test_from_makes_the_error_of_a_kdl_error
    error = De::Error.from(parse_error("foo 1."))

    assert_instance_of De::Error, error
    assert_equal "Failed to parse KDL document", error.message
    assert_equal 4...6, error.span
    assert_equal parse_error("foo 1.").diagnostics.first, error.diagnostic
    assert_equal FLOAT_ERROR, error.debug
  end

  # With no diagnostic there is no span, and so no diagnostic either
  # (src/de.rs:240-253).
  def test_an_error_from_no_diagnostics_has_no_span_or_diagnostic
    error = De::Error.from(Kdl::KdlError.new(input: "x", diagnostics: []))

    assert_nil error.span
    assert_nil error.diagnostic
    assert_equal 'Error { msg: "Failed to parse KDL document", input: Some("x"), span: None, label: None, ' \
      "diagnostics: [] }", error.debug
  end

  def test_from_takes_only_a_kdl_error
    assert_raises(TypeError) { De::Error.from("foo 1.") }
  end

  def test_from_answers_an_instance_of_its_receiver
    subclass = Class.new(De::Error)

    assert_instance_of subclass, subclass.from(parse_error("foo 1."))
  end

  # An error Ruby code raises with a message is serde's `custom` error,
  # which holds only the message (src/de.rs:315-319).
  def test_an_error_made_with_a_message_holds_only_the_message
    error = De::Error.new("expected a port")

    assert_equal "expected a port", error.message
    assert_nil error.span
    assert_nil error.diagnostic
    assert_equal 'Error { msg: "expected a port", input: None, span: None, label: None, diagnostics: [] }',
      error.debug
  end

  # Marshal copies the exception whole. The crate's error it holds for
  # another gem's Rust keeps its message alone (test_sharing.rb).
  def test_a_marshal_copy_of_an_error_keeps_every_field
    error = assert_raises(De::Error) { De.from_str("port 80.") }
    copy = Marshal.load(Marshal.dump(error))

    assert_equal [error.message, error.span, error.debug], [copy.message, copy.span, copy.debug]
    assert_equal error.diagnostic.to_h, copy.diagnostic.to_h
    assert_equal [error.source_code, error.severity], [copy.source_code, copy.severity]
  end

  # serde's provided constructors take only text and numbers, and build the
  # error through `custom` (serde_core 1.0.230 src/de/mod.rs:245-296). The
  # text is what serde formats.
  def test_missing_field_is_serdes_message
    error = De::Error.missing_field("port")

    assert_instance_of De::Error, error
    assert_equal "missing field `port`", error.message
    assert_nil error.span
    assert_nil error.diagnostic
    assert_equal 'Error { msg: "missing field `port`", input: None, span: None, label: None, diagnostics: [] }',
      error.debug
  end

  def test_duplicate_field_is_serdes_message
    assert_equal "duplicate field `port`", De::Error.duplicate_field("port").message
  end

  # The names an unknown field or variant was expected to be are one, two,
  # or more, or none (src/de/mod.rs:259-292, OneOf at :2333-2355).
  def test_unknown_field_lists_what_was_expected
    assert_equal "unknown field `prot`, there are no fields", De::Error.unknown_field("prot", []).message
    assert_equal "unknown field `prot`, expected `port`", De::Error.unknown_field("prot", ["port"]).message
    assert_equal "unknown field `prot`, expected `port` or `host`",
      De::Error.unknown_field("prot", %w[port host]).message
    assert_equal "unknown field `prot`, expected one of `port`, `host`, `tls`",
      De::Error.unknown_field("prot", %w[port host tls]).message
  end

  def test_unknown_variant_lists_what_was_expected
    assert_equal "unknown variant `x`, there are no variants", De::Error.unknown_variant("x", []).message
    assert_equal "unknown variant `x`, expected `a`", De::Error.unknown_variant("x", ["a"]).message
    assert_equal "unknown variant `x`, expected `a` or `b`", De::Error.unknown_variant("x", %w[a b]).message
    assert_equal "unknown variant `x`, expected one of `a`, `b`, `c`",
      De::Error.unknown_variant("x", %w[a b c]).message
  end

  # `&dyn Expected` is a String, since serde implements `Expected` for
  # `&str` (src/de/mod.rs:499-503) and a Ruby caller has no other.
  def test_invalid_length_is_serdes_message
    assert_equal "invalid length 2, expected a tuple of 3", De::Error.invalid_length(2, "a tuple of 3").message
    assert_equal "invalid length 0, expected ", De::Error.invalid_length(0, "").message
    assert_equal "invalid length #{(2 ** 64) - 1}, expected x", De::Error.invalid_length((2 ** 64) - 1, "x").message
  end

  # serde's `invalid_type` and `invalid_value` take its `Unexpected`
  # (serde_core 1.0.230 src/de/mod.rs:213, :231, :338-399): a variant
  # without data is its Symbol, and one with data a Hash of one pair from
  # its Symbol to what it holds. The text is serde's `Display`.
  def test_invalid_type_and_invalid_value_are_serdes_messages
    assert_equal "invalid type: boolean `true`, expected a string",
      De::Error.invalid_type({ Bool: true }, "a string").message
    assert_equal "invalid value: integer `7`, expected a port",
      De::Error.invalid_value({ Unsigned: 7 }, "a port").message
    assert_equal 'Error { msg: "invalid type: map, expected a port", input: None, span: None, label: None, ' \
      "diagnostics: [] }", De::Error.invalid_type(:Map, "a port").debug
  end

  def test_unexpected_prints_each_variant_as_serde_does
    [
      [{ Bool: false }, "boolean `false`"],
      [{ Unsigned: (2 ** 64) - 1 }, "integer `#{(2 ** 64) - 1}`"],
      [{ Signed: -(2 ** 63) }, "integer `#{-(2 ** 63)}`"],
      [{ Float: 1.0 }, "floating point `1.0`"],
      [{ Float: 1.5 }, "floating point `1.5`"],
      [{ Float: Float::INFINITY }, "floating point `inf`"],
      [{ Char: "\u00E9" }, "character `\u00E9`"],
      [{ Str: "a \"b\"\n" }, 'string "a \\"b\\"\\n"'],
      [{ Bytes: "\xFF".b }, "byte array"],
      [{ Other: "unoriginal superhero" }, "unoriginal superhero"],
      [:Unit, "unit value"],
      [:Option, "Option value"],
      [:NewtypeStruct, "newtype struct"],
      [:Seq, "sequence"],
      [:Map, "map"],
      [:Enum, "enum"],
      [:UnitVariant, "unit variant"],
      [:NewtypeVariant, "newtype variant"],
      [:TupleVariant, "tuple variant"],
      [:StructVariant, "struct variant"],
    ].each do |unexp, text|
      assert_equal "invalid type: #{text}, expected x", De::Error.invalid_type(unexp, "x").message, unexp.inspect
    end
  end

  def test_unexpected_refuses_what_serde_does_not_hold
    assert_raises(TypeError) { De::Error.invalid_type("Unit", "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ "Bool" => true }, "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ Bool: 1 }, "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ Unsigned: 1.0 }, "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ Float: 1 }, "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ Str: :a }, "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ Bytes: [1] }, "x") }
    assert_raises(TypeError) { De::Error.invalid_type({ Char: "ab" }, "x") }
    assert_raises(TypeError) { De::Error.invalid_value(:Unit, :x) }
    assert_raises(ArgumentError) { De::Error.invalid_type(:Bool, "x") }
    assert_raises(ArgumentError) { De::Error.invalid_type({ Unit: nil }, "x") }
    assert_raises(ArgumentError) { De::Error.invalid_type(:Struct, "x") }
    assert_raises(ArgumentError) { De::Error.invalid_type({ Bool: true, Seq: nil }, "x") }
    assert_raises(ArgumentError) { De::Error.invalid_type({}, "x") }
    assert_raises(RangeError) { De::Error.invalid_type({ Unsigned: -1 }, "x") }
    assert_raises(RangeError) { De::Error.invalid_type({ Signed: 2 ** 63 }, "x") }
  end

  def test_the_constructors_answer_an_instance_of_their_receiver
    subclass = Class.new(De::Error)

    assert_instance_of subclass, subclass.missing_field("a")
    assert_instance_of subclass, subclass.duplicate_field("a")
    assert_instance_of subclass, subclass.unknown_field("a", ["b"])
    assert_instance_of subclass, subclass.unknown_variant("a", ["b"])
    assert_instance_of subclass, subclass.invalid_length(1, "b")
    assert_instance_of subclass, subclass.invalid_type(:Seq, "b")
    assert_instance_of subclass, subclass.invalid_value(:Seq, "b")
  end

  def test_the_constructors_keep_text_as_given
    assert_equal "missing field `na\u00EFve \n`", De::Error.missing_field("na\u00EFve \n").message
    assert_equal "unknown field `\u00E9`, expected `\u00FC`", De::Error.unknown_field("\u00E9", ["\u00FC"]).message
  end

  def test_the_constructors_refuse_what_is_not_text_or_a_count
    assert_raises(TypeError) { De::Error.missing_field(:port) }
    assert_raises(TypeError) { De::Error.duplicate_field(nil) }
    assert_raises(TypeError) { De::Error.unknown_field(1, []) }
    assert_raises(TypeError) { De::Error.unknown_field("a", "b") }
    assert_raises(TypeError) { De::Error.unknown_field("a", [:b]) }
    assert_raises(TypeError) { De::Error.unknown_variant("a", nil) }
    assert_raises(TypeError) { De::Error.unknown_variant("a", ["b", 1]) }
    assert_raises(TypeError) { De::Error.invalid_length("1", "b") }
    assert_raises(TypeError) { De::Error.invalid_length(1.5, "b") }
    assert_raises(TypeError) { De::Error.invalid_length(1, :b) }
  end

  def test_invalid_length_refuses_what_a_usize_cannot_hold
    assert_raises(RangeError) { De::Error.invalid_length(-1, "b") }
    assert_raises(RangeError) { De::Error.invalid_length(2 ** 64, "b") }
  end

  def test_the_constructors_refuse_text_that_is_not_utf8
    assert_raises(EncodingError) { De::Error.missing_field("\xFF".b.force_encoding(Encoding::UTF_8)) }
  end
end
