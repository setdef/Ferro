# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: Apache-2.0
# SPDX-SnippetCopyrightText: 2020 Kat Marchán
# SPDX-SnippetComment: the basic_parsing, parsing, span_test, and
#   parse_examples tests of kdl 6.7.1 src/document.rs:610-729, 900-1091,
#   ported. parsing stops before its last part, which changes the document
#   through nodes_mut, a method later releases bind.
#++

# kdl's own tests of reading a document, through the gem's readers.
class TestDocumentPorted < Minitest::Test
  include KdlSuite

  Value = Ferro::Kdl::KdlValue

  def test_basic_parsing
    src = <<~KDL
      // Hello, world!
      node 1
      node two
      node item="three";
      node {
          nested 1 2 3
          nested_2 hi "world"
      }
      (type)node ("type")what?
      +false #true
      null_id null_prop=#null
              foo indented
      // normal comment?
      /- comment
      /* block comment */
      inline /*comment*/ here
      another /-comment there


      after some whitespace
      trailing /* multiline */
      trailing // single line
    KDL

    KdlDocument.from_str(src)
  end

  PARSING = "\n// This is the first node\nfoo 1 2 three #null #true bar=\"baz\" {\n    - 1\n    - 2\n    - three\n    " \
    "(mytype)something (\"name\")else\r\n}\n\nnull_id null_prop=#null\ntrue_id true_prop=#null\n+false #true\n\n" \
    "         bar \"indented\" // trailing whitespace after this\t\n/*\nSome random comment\n */\n\na; b; c;\n" \
    "/-commented \"node\"\n\nanother /*foo*/ \"node\" /-1 /*bar*/ #null;\nfinal;"

  def test_parsing
    doc = KdlDocument.from_str(PARSING)

    assert_equal Value.from(1), doc.get_arg("foo")
    assert_equal [Value.from(1), Value.from(2), Value.from("three")], doc.iter_dash_args("foo").to_a
    assert_equal "", doc.format.leading

    foo = doc.get("foo")

    assert_equal "\n// This is the first node\n", foo.format.leading
    assert_equal "\n", foo.format.terminator
    assert_equal Value.from("three"), foo[2]
    assert_equal Value.from("baz"), foo["bar"]
    assert_equal Value.from("else"), foo.children.get_arg("something")
    assert_equal Value.from("node"), doc.get_arg("another")

    assert_same Value::Null, doc.get("null_id")["null_prop"]
    assert_same Value::Null, doc.get("true_id")["true_prop"]
    assert_equal Value::Bool.new(true), doc.get("+false")[0]
    assert_equal "\n         bar \"indented\" // trailing whitespace after this\t\n", doc.get("bar").to_s
    assert_equal "/*\nSome random comment\n */\n\na;", doc.get("a").to_s
    assert_equal " b;", doc.get("b").to_s

    # Round-tripping works.
    assert_equal PARSING, doc.to_s
  end

  private def check_spans_for_doc(doc, source)
    doc.nodes.each { |node| check_spans_for_node(node, source) }
  end

  private def check_spans_for_node(node, source)
    check_span_for_ident(node.name, source)
    check_span_for_ident(node.ty, source) if node.ty
    node.entries.each do |entry|
      check_span_for_ident(entry.name, source) if entry.name
      check_span_for_ident(entry.ty, source) if entry.ty
      format = entry.format
      check_span(format.value_repr, entry.span, source) if format && entry.name.nil? && entry.ty.nil?
    end
    check_spans_for_doc(node.children, source) if node.children
  end

  private def check_span_for_ident(ident, source)
    check_span(ident.repr || ident.value, ident.span, source)
  end

  private def check_span(expected, span, source)
    assert_equal expected, source.byteslice(span)
  end

  SPAN_INPUT = <<~KDL.then { |text| "\n#{text}\n" }
    this {
        is (a)"cool" document="to" read=(int)5 10.1 (u32)0x45
        and x="" {
            "it" /*shh*/ "has"="💯" ##"the"##
            Best🎊est
            "syntax ever"
        }
        "yknow?" 0x10
    }
    // that's
    nice
    inline { time; to; live "our" "dreams"; "y;all" }
  KDL

  def test_span
    input = SPAN_INPUT
    doc = KdlDocument.from_str(input)

    # First check that all the identity-spans are correct
    check_spans_for_doc(doc, input)

    # The whole document should be everything from the first node until the
    # last before_terminator whitespace.
    check_span(input.byteslice(1...(input.bytesize - 2)), doc.span, input)

    is_node = doc.get("this").children.get("is")

    check_span(%(is (a)"cool" document="to" read=(int)5 10.1 (u32)0x45), is_node.span, input)
    check_span(%{(a)"cool"}, is_node.entry(0).span, input)
    check_span("read=(int)5", is_node.entry("read").span, input)
    check_span("10.1", is_node.entry(1).span, input)
    check_span("(u32)0x45", is_node.entry(2).span, input)

    and_node = doc.get("this").children.get("and")

    check_span(<<~KDL.chomp, and_node.span, input)
      and x="" {
              "it" /*shh*/ "has"="💯" ##"the"##
              Best🎊est
              "syntax ever"
          }
    KDL
    check_span(<<~KDL.chomp, and_node.children.span, input)
      "it" /*shh*/ "has"="💯" ##"the"##
              Best🎊est
              "syntax ever"
    KDL
    check_span(%(x=""), and_node.entry("x").span, input)

    it_node = and_node.children.get("it")

    check_span(%("it" /*shh*/ "has"="💯" ##"the"##), it_node.span, input)
    check_span(%("has"="💯"), it_node.entry("has").span, input)
    check_span(%(##"the"##), it_node.entry(0).span, input)

    inline_node = doc.get("inline")

    check_span(%(inline { time; to; live "our" "dreams"; "y;all" }), inline_node.span, input)
    inline_children = inline_node.children

    check_span(%(time; to; live "our" "dreams"; "y;all" ), inline_children.span, input)
    inline_nodes = inline_children.nodes

    check_span("time", inline_nodes[0].span, input)
    check_span("to", inline_nodes[1].span, input)
    check_span(%(live "our" "dreams"), inline_nodes[2].span, input)
    check_span(%("y;all" ), inline_nodes[3].span, input)
  end

  def test_parse_examples
    %w[kdl-schema Cargo ci nuget website zellij zellij-unquoted-bindings].each do |name|
      text = File.read(File.join(KdlSuite.crate_dir, "examples", "#{name}.kdl"), encoding: "UTF-8")

      assert_instance_of KdlDocument, KdlDocument.from_str(text), name
    end
  end
end

#--
# SPDX-SnippetEnd
#++
