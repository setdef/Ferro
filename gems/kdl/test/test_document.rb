# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlDocument's readers: each answers a frozen snapshot of what it reads
# (gems/kdl/docs/contributors/design.md, "Readers").
class TestDocument < Minitest::Test
  include KdlSuite

  def test_nodes_are_the_documents_nodes_in_order
    document = KdlDocument.parse("a 1\nb { c }\na 2\n")

    assert_equal %w[a b a], document.nodes.map { |node| node.name.value }
    assert_equal ["c"], document.nodes[1].children.nodes.map { |node| node.name.value }
    assert_empty KdlDocument.parse("// nothing\n").nodes
  end

  # The crate's get finds the first node of a name (src/document.rs:80-82).
  def test_get_answers_the_first_node_of_a_name_or_nil
    document = KdlDocument.parse("a 1\nb\na 2\n")

    assert_equal "a 1\n", document.get("a").to_s
    assert_equal document.nodes.first, document.get("a")
    assert_nil document.get("z")
    assert_raises(TypeError) { document.get(:a) }
  end

  # Two nodes equal in every field the crate compares (its PartialEq
  # ignores only the span) are told apart by where they are, as Rust's
  # reference tells them apart: get answers the node the crate found.
  def test_get_answers_the_node_the_crate_found_among_equal_nodes
    document = KdlDocument.parse("a 1\na 1\n")
    nodes = document.nodes

    assert_equal nodes[0], nodes[1]
    refute_equal nodes[0].span, nodes[1].span
    assert_equal nodes[0].span, document.get("a").span
  end

  def test_what_the_readers_answer_is_frozen_deeply
    document = KdlDocument.parse("a { b }\n")

    refute_predicate document, :frozen?
    [
      document.nodes,
      document.nodes.first,
      document.get("a"),
      document.get("a").children,
      document.format,
      document.format.leading,
].each { |snapshot| assert_predicate snapshot, :frozen? }
    assert_raises(FrozenError) { document.nodes << document.nodes.first }
  end

  # A document's len is the length of its text in bytes, as the crate's
  # counts it (src/document.rs:212-219).
  def test_len_counts_the_bytes_of_the_text
    document = KdlDocument.parse(%(a "é"))

    assert_equal 6, document.len
    assert_equal document.to_s.bytesize, document.len
    refute document.is_empty
    assert_predicate KdlDocument.parse(""), :is_empty
    refute KdlDocument.parse("  ").is_empty
  end

  def test_the_span_is_a_range_of_byte_offsets
    text = %(é 1\nb)
    document = KdlDocument.parse(text)

    assert_equal 0...(text.bytesize), document.span
    assert_equal "b", text.byteslice(document.get("b").span)
  end

  def test_the_format_holds_the_text_around_the_nodes
    document = KdlDocument.parse("\n// lead\na\n")

    assert_instance_of Kdl::KdlDocumentFormat, document.format
    assert_equal document.to_s, document.format.leading + document.nodes.map(&:to_s).join + document.format.trailing
  end

  def test_children_are_a_document_that_compares_as_one
    document = KdlDocument.parse("a { b 1; }\nc { b 1; }\n")
    first = document.get("a").children
    second = document.get("c").children

    assert_instance_of KdlDocument, first
    assert_equal first, second
    assert_equal first.hash, second.hash
    assert_equal ["b"], first.nodes.map { |node| node.name.value }
  end

  # get_arg reads the first argument of the first node of a name, and
  # iter_args every argument of it (src/document.rs:109-140).
  def test_get_arg_and_iter_args_read_the_arguments_of_the_first_node_of_a_name
    document = KdlDocument.parse("foo 1 key=2 3\nfoo 4\nbar\n")
    value = Kdl::KdlValue

    assert_equal value.from(1), document.get_arg("foo")
    assert_nil document.get_arg("bar")
    assert_nil document.get_arg("z")
    args = document.iter_args("foo")

    assert_instance_of Enumerator, args
    assert_equal [value.from(1), value.from(3)], args.to_a
    assert_equal value.from(1), args.next
    assert(args.all?(&:frozen?))
    assert_empty document.iter_args("bar").to_a
    assert_empty document.iter_args("z").to_a
  end

  # iter_dash_args reads the first argument of each child named "-" of the
  # first node of a name (src/document.rs:150-182).
  def test_iter_dash_args_reads_the_dash_children
    document = KdlDocument.parse("foo {\n  - 1\n  - 2\n  other 3\n  -\n  - #false\n}\nbar\n")

    assert_instance_of Enumerator, document.iter_dash_args("foo")
    assert_equal [1, 2, false], document.iter_dash_args("foo").map { |value| value.to_a.first }
    assert_empty document.iter_dash_args("bar").to_a
  end

  # What iter_args answers reads the document as it was when it was called.
  def test_an_args_enumerator_walks_again_from_the_start
    args = KdlDocument.parse("foo 1 2").iter_args("foo")

    assert_equal [1, 2], args.map { |value| value.to_a.first }
    assert_equal [1, 2], args.map { |value| value.to_a.first }
  end

  # The examples in the reference entries of KdlDocument, KdlNode, and the
  # format types.
  def test_the_reference_examples
    assert_equal %w[a b], KdlDocument.parse("a 1\nb 2\n").nodes.map { |node| node.name.value }
    assert_equal "a 1\n", KdlDocument.parse("a 1\na 2\n").get("a").to_s
    assert_equal "a 1\nb 2", "a 1\nb 2".byteslice(KdlDocument.parse("a 1\nb 2").span)
    commented = KdlDocument.parse("// top\nnode\n")

    assert_equal "", commented.format.leading
    assert_equal "// top\n", commented.nodes.first.format.leading
    assert_equal Kdl::KdlDocumentFormat.default, commented.format
    assert_equal "\n  name my-pkg\n", KdlDocument.parse("package {\n  name my-pkg\n}\n").get("package").children.get("name").to_s
    assert_equal "b 2", "a 1\nb 2".byteslice(KdlDocument.parse("a 1\nb 2").get("b").span)
    assert_equal "// b\nb 2\n", KdlDocument.parse("a 1\n// b\nb 2\n").get("b").to_s
    assert_equal "my node", Kdl::KdlNode.parse(%("my node" 1)).name.value
    assert_equal "date", Kdl::KdlNode.parse("(date)due").ty.value
    assert_equal ";", Kdl::KdlNode.parse("a;").format.terminator
    assert_equal 3, Kdl::KdlNode.parse("a 1 2 key=3").len
    assert_predicate Kdl::KdlNode.parse("a { b }"), :is_empty
    refute_equal Kdl::KdlNode.parse("a 1"), Kdl::KdlNode.parse("a  1")
    assert_equal "  ", Kdl::KdlNode.parse("  node;").format.leading
    assert_equal Kdl::KdlValue.from(1), KdlDocument.parse("foo 1\nbar #false\n").get_arg("foo")
    assert_equal [1, 2, 3], KdlDocument.parse("foo 1 2 3\nbar #false\n").iter_args("foo").map(&:as_integer)
    assert_equal %w[1 2 #false], KdlDocument.parse("foo {\n  - 1\n  - 2\n  - #false\n}\n").iter_dash_args("foo").map(&:to_s)
    assert_equal [" 1", " key=2"], Kdl::KdlNode.parse("a 1 key=2").entries.map(&:to_s)
    assert_equal 2, Kdl::KdlNode.parse("a 1 key=2").get("key").as_integer
    world = KdlDocument.parse("hello 1 2 3\n\n// Comment\nworld prop=string-value {\n    child 1\n}\n").get("world")

    assert_equal "string-value", world["prop"].as_string
  end
end
