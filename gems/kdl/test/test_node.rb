# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlNode: a node parsed alone or read from a document, its readers, and
# what its derives give it (gems/kdl/docs/contributors/design.md, "Readers").
class TestNode < Minitest::Test
  include KdlSuite

  Node = Ferro::Kdl::KdlNode
  NodeFormat = Ferro::Kdl::KdlNodeFormat
  Identifier = Ferro::Kdl::KdlIdentifier
  Value = Ferro::Kdl::KdlValue

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the parsing test of kdl 6.7.1 src/node.rs:921-951,
  #   ported
  #++

  def test_parsing
    node = Node.from_str(%(\n\t  ("ty")"node" 0xDEADbeef;\n))

    assert_equal Identifier.from_str(%("ty")), node.ty
    assert_equal Identifier.from_str(%("node")), node.name
    assert_equal Kdl::KdlEntry.from_str(" 0xDEADbeef"), node.entry(0)
    assert_equal NodeFormat.new(leading: "\n\t  ", before_terminator: "", terminator: ";", trailing: "\n",
      before_ty_name: "", after_ty_name: "", after_ty: "", before_children: ""), node.format

    node = Node.from_str(%(node test {\n    link "blah" anything=self\n}\n))

    assert_equal Kdl::KdlEntry.from_str(" test"), node.entry(0)
    assert_equal 1, node.children.nodes.size
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_parse_and_from_str_read_a_node_alike
    text = "(t)a 1 key=2 {\n  b\n}\n"

    assert_equal Node.parse(text), Node.from_str(text)
    assert_equal text, Node.parse(text).to_s
    assert_raises(Kdl::KdlError) { Node.parse("a 1.") }
    assert_raises(Kdl::KdlError) { Node.from_str("a 1.") }
  end

  def test_a_failed_parse_carries_the_text_and_each_fault
    error = assert_raises(Kdl::KdlError) { Node.parse("a 1.") }

    assert_equal "a 1.", error.input
    refute_empty error.diagnostics
  end

  def test_readers_read_the_node
    node = Node.parse("a 1 b=2 {\n  c\n  d\n}")

    assert_equal "a", node.name.value
    assert_nil node.ty
    assert_equal %w[c d], node.children.nodes.map { |child| child.name.value }
    assert_equal 2, node.len
    refute node.is_empty
    assert_predicate Node.parse("a"), :is_empty
    assert_nil Node.parse("a").children
  end

  # A node's span is a Range of byte offsets into the text it was read from.
  def test_the_span_counts_bytes
    text = %(é "😀" { b; })
    node = Node.parse(text)

    assert_equal 0...(text.bytesize), node.span
    assert_equal "b", text.byteslice(node.children.nodes.first.span)
  end

  def test_a_parsed_node_is_the_callers_own_and_what_its_readers_answer_is_frozen
    node = Node.parse("(t)a {\n  b\n}")

    refute_predicate node, :frozen?
    [
      node.name,
      node.ty,
      node.children,
      node.children.nodes,
      node.children.nodes.first,
      node.format,
      node.format.leading,
].each { |snapshot| assert_predicate snapshot, :frozen? }
    assert_raises(FrozenError) { node.name.set_value("z") }
    assert_raises(FrozenError) { node.children.nodes << node }
  end

  def test_entries_are_the_arguments_and_properties_in_order
    node = Node.parse("a 1 key=2 3")

    assert_equal [" 1", " key=2", " 3"], node.entries.map(&:to_s)
    assert_predicate node.entries, :frozen?
    assert_empty Node.parse("a").entries
  end

  # The crate counts arguments alone for an index, and finds the last
  # property of a name, as the KDL specification has it
  # (src/node.rs:154-186).
  def test_entry_and_get_find_an_argument_by_index_and_a_property_by_name
    node = Node.parse("a 1 key=2 3 key=4")

    assert_equal " 3", node.entry(1).to_s
    assert_equal " key=4", node.entry("key").to_s
    assert_equal Value.from(3), node.get(1)
    assert_equal Value.from(4), node.get("key")
    assert_equal Value.from(4), node.get(Kdl::NodeKey::Key.new(Identifier.from("key")))
    assert_nil node.entry(2)
    assert_nil node.get("other")
    assert_raises(TypeError) { node.get(:key) }
    assert_raises(RangeError) { node.get(-1) }
  end

  # Entries equal in every field the crate compares are told apart by where
  # they are, so entry answers the one the crate found, the second argument
  # or the last property, and not the first equal one.
  def test_entry_answers_the_entry_the_crate_found_among_equal_entries
    node = Node.parse("a 1 1 key=2 key=2")
    arguments = node.entries.first(2)
    properties = node.entries.last(2)

    assert_equal arguments[0], arguments[1]
    refute_equal arguments[0].span, arguments[1].span
    assert_equal arguments[1].span, node.entry(1).span
    refute_equal properties[0].span, properties[1].span
    assert_equal properties[1].span, node.entry("key").span
  end

  def test_index_reads_as_rusts_index
    node = Node.parse("a 1 key=#null")

    assert_equal Value.from(1), node[0]
    assert_same Value::Null, node["key"]
  end

  # Each input the crate's Index impls panic on is refused first, with the
  # panic's text and the class Ruby raises for a missing index or key
  # (src/node.rs:781-801; entry.rs's Rust tests drive the real panics).
  def test_index_refuses_what_the_crate_panics_on
    node = Node.parse("a 1 key=2")

    out_of_range = assert_raises(IndexError) { node[1] }

    assert_equal "Argument out of range.", out_of_range.message
    refute_kind_of KeyError, out_of_range
    missing = assert_raises(KeyError) { node["other"] }

    assert_equal "No such property.", missing.message
    assert_same node, missing.receiver
    assert_equal "other", missing.key
    assert_raises(RangeError) { node[-1] }
    assert_raises(TypeError) { node[Kdl::NodeKey.from(0)] }
    assert_raises(TypeError) { node[:key] }
  end

  # The constructors answer an instance of their receiver, and what a reader
  # answers is the crate's type (docs/contributors/design/translation.md).
  def test_parse_on_a_subclass_answers_the_subclass
    subclass = Class.new(Node)

    assert_instance_of subclass, subclass.parse("a { b }")
    assert_instance_of subclass, subclass.from_str("a")
    assert_instance_of Node, subclass.parse("a { b }").children.nodes.first
  end

  # The crate's PartialEq and Hash leave the span out (src/node.rs:32-52).
  def test_nodes_compare_and_hash_without_their_spans
    first = Kdl::KdlDocument.parse("x\na 1").nodes.last
    second = Kdl::KdlDocument.parse("long_name\na 1").nodes.last

    refute_equal first.span, second.span
    assert_equal first, second
    assert first.eql?(second)
    assert_equal first.hash, second.hash
    refute_equal first, Kdl::KdlDocument.parse("x\na 2").nodes.last
    refute_equal first, first.to_s
  end

  def test_debug_is_the_crates_text
    debug = Node.parse("a").debug

    assert debug.start_with?('KdlNode { ty: None, name: KdlIdentifier { value: "a", repr: Some("a")'), debug
    assert_includes debug, "span: SourceSpan { offset: SourceOffset(0), length: 1 }"
  end

  def test_a_copy_reads_and_compares_as_the_original
    node = Kdl::KdlDocument.parse("a 1 { b }").nodes.first
    copy = node.dup

    assert_equal node, copy
    assert_equal node.to_s, copy.to_s
    refute_predicate copy, :frozen?
  end

  def test_the_format_types_debug_and_default_as_the_crate_derives
    assert_equal NodeFormat.new("", "", "", "", "", "", "", ""), NodeFormat.default
    assert_equal 'KdlNodeFormat { leading: "", before_ty_name: "", after_ty_name: "", after_ty: "", ' \
      'before_children: "", before_terminator: "", terminator: ";", trailing: "" }',
      NodeFormat.default.with(terminator: ";").debug
    assert_equal 'KdlDocumentFormat { leading: "a", trailing: "" }',
      Kdl::KdlDocumentFormat.default.with(leading: "a").debug
    assert_equal Kdl::KdlDocumentFormat.new(leading: "", trailing: ""), Kdl::KdlDocumentFormat.default
  end

  def test_a_format_made_by_hand_refuses_a_field_that_is_not_a_string_at_once
    [Kdl::KdlDocumentFormat, NodeFormat, Kdl::KdlEntryFormat].each do |format|
      format.members.reject { |member| member == :autoformat_keep }.each do |member|
        [1, nil, :a].each do |wrong|
          assert_raises(TypeError, "#{format} #{member}: #{wrong.inspect}") { format.default.with(member => wrong) }
        end
      end
    end
    assert_raises(TypeError) { Kdl::KdlDocumentFormat.new(leading: 1, trailing: "") }
    assert_raises(TypeError) { Kdl::KdlDocumentFormat.new("", nil) }
    assert_raises(TypeError) { NodeFormat.new("", "", "", "", "", "", "", 1) }
    assert_raises(TypeError) { Kdl::KdlEntryFormat.new("", "", "", "", "", "", "", 1, false) }
  end

  def test_an_entry_format_made_by_hand_refuses_a_field_that_is_not_true_or_false_at_once
    [nil, 1, "true", :a].each do |wrong|
      assert_raises(TypeError) { Kdl::KdlEntryFormat.default.with(autoformat_keep: wrong) }
    end
    assert_raises(TypeError) { Kdl::KdlEntryFormat.new("", "", "", "", "", "", "", "", nil) }
    assert Kdl::KdlEntryFormat.default.with(autoformat_keep: true).autoformat_keep
  end

  def test_a_format_made_by_hand_still_reports_a_missing_or_unknown_field
    assert_raises(ArgumentError) { Kdl::KdlDocumentFormat.new(leading: "") }
    assert_raises(ArgumentError) { Kdl::KdlDocumentFormat.new(leading: "", trailing: "", extra: "") }
    assert_raises(ArgumentError) { Kdl::KdlEntryFormat.new(value_repr: "") }
  end
end
