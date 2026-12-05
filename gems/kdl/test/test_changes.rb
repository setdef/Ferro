# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The methods that change a document, a node, or an entry in place, as the
# crate's `&mut self` methods do: each answers nil, refuses a frozen
# receiver, and changes nothing a reader answered or a copy holds
# (gems/kdl/docs/contributors/design.md, "Changes").
class TestChanges < Minitest::Test
  include KdlSuite

  KdlNode = Ferro::Kdl::KdlNode
  KdlEntry = Ferro::Kdl::KdlEntry
  KdlIdentifier = Ferro::Kdl::KdlIdentifier
  KdlValue = Ferro::Kdl::KdlValue

  # The crate's canonical_clear_fmt test (src/document.rs:580-609): two
  # documents that differ only in formatting are equal once it is cleared.
  def test_clear_format_recursive_makes_documents_that_differ_in_format_equal
    left = KdlDocument.parse(<<~KDL)

      // There is a node here
      first_node /*with cool comments, too */ param=1.03e2 /-"commented" "argument" {
          // With nested nodes too
          nested 1 2 3
          nested_2 "hi" "world" // this one is cool
      }
      second_node param=153 { nested one=1 two=2; }
    KDL
    right = KdlDocument.parse(<<~KDL)

      first_node param=103.0       "argument" {
              // Different indentation, because
              // Why not
              nested 1 2 3
              nested_2 "hi" /* actually, "hello" */ "world"
      }
      // There is a node here
      second_node /* This time, the comment is here */ param=153 {
              nested one=1 two=2
      }
    KDL

    refute_equal left, right
    assert_nil left.clear_format_recursive
    right.clear_format_recursive

    assert_equal left, right
  end

  # The crate's simple_autoformat and simple_autoformat_no_comments tests
  # (src/document.rs:823-840, 879-898).
  def test_autoformat_indents_each_level_and_the_no_comments_form_drops_comments
    document = KdlDocument.parse("a { b { c { }; }; }")
    commented = KdlDocument.parse("// a comment\na {\n// another comment\n b { c { // another comment\n }; }; }")

    assert_nil document.autoformat
    assert_nil commented.autoformat_no_comments

    formatted = "a {\n    b {\n        c {\n\n        }\n    }\n}\n"

    assert_equal formatted, document.to_s
    assert_equal formatted, commented.to_s
  end

  def test_clear_format_drops_the_text_around_the_nodes_and_keeps_theirs
    document = KdlDocument.parse("\n// lead\na  1 // tail\n\n")

    assert_nil document.clear_format

    assert_nil document.format
    assert_equal "\n// lead\na  1 // tail\n", document.to_s
  end

  def test_set_format_stores_the_format_and_refuses_another_class
    document = KdlDocument.parse("a\n")
    format = Kdl::KdlDocumentFormat.new(leading: "// top\n", trailing: "// end\n")

    assert_nil document.set_format(format)

    assert_equal format, document.format
    assert_equal "// top\na\n// end\n", document.to_s
    assert_raises(TypeError) { document.set_format(leading: "", trailing: "") }
  end

  # set_span takes what miette converts into a SourceSpan, as
  # KdlIdentifier#set_span does, and refuses the one range miette panics on.
  def test_set_span_takes_an_offset_a_pair_or_a_range
    document = KdlDocument.parse("a")

    assert_nil document.set_span(2...5)
    assert_equal 2...5, document.span
    document.set_span([1, 4])

    assert_equal 1...5, document.span
    document.set_span(3)

    assert_equal 3...3, document.span
    error = assert_raises(RangeError) { document.set_span(0..((2 ** 64) - 1)) }
    assert_equal "length of inclusive range should fit in a usize", error.message
    assert_raises(TypeError) { document.set_span("1") }
  end

  # ensure_v2 rewrites what KDL version 2 writes otherwise: a string that is
  # a plain identifier loses its quotes (src/entry.rs:224-286).
  def test_ensure_v2_rewrites_each_entry_as_version_2_writes_it
    document = KdlDocument.parse(%(a "b" { c "d"; }\n))

    assert_nil document.ensure_v2
    assert_equal "a b { c d; }\n", document.to_s
  end

  def test_a_frozen_document_refuses_every_change
    document = KdlDocument.parse("a\n").freeze
    calls = [
      [:set_span, 1],
      [:set_format, Kdl::KdlDocumentFormat.default],
      [:clear_format],
      [:clear_format_recursive],
      [:autoformat],
      [:autoformat_no_comments],
      [:ensure_v2],
]

    calls.each do |name, *arguments|
      error = assert_raises(FrozenError, name.to_s) { document.public_send(name, *arguments) }
      assert_same document, error.receiver
    end
    assert_equal "a\n", document.to_s
  end

  # What a reader answered is a copy, frozen, so a change to it raises where
  # it would otherwise be lost.
  def test_what_a_reader_answered_refuses_every_change
    document = KdlDocument.parse("a 1 { b }\n")

    assert_raises(FrozenError) { document.nodes.first.set_name("z") }
    assert_raises(FrozenError) { document.get("a").children.autoformat }
    assert_raises(FrozenError) { document.nodes.first.entries.first.set_value(2) }
    assert_equal "a 1 { b }\n", document.to_s
  end

  # A reader's copy keeps what it read, and the document's changes do not
  # reach it, as Rust's borrow checker keeps a reference from outliving one.
  def test_a_change_leaves_what_a_reader_answered_as_it_was
    document = KdlDocument.parse("a { b }\n")
    nodes = document.nodes
    children = document.get("a").children

    document.autoformat

    assert_equal "a { b }\n", nodes.first.to_s
    assert_equal " b ", children.to_s
    assert_equal "a {\n    b\n}\n", document.to_s
  end

  # dup and clone copy as the crate's Clone does, so a change to the copy
  # leaves the original as it was, and the other way round.
  def test_a_copy_changes_alone
    document = KdlDocument.parse("a { b }\n")
    copy = document.dup
    clone = document.clone

    copy.autoformat
    document.clear_format_recursive

    assert_equal "a {\n    b\n}\n", copy.to_s
    assert_equal "a { b }\n", clone.to_s
    assert_equal "a {\n    b}", document.to_s
    refute_predicate copy, :frozen?
  end

  def test_a_node_each_yields_is_the_callers_own_and_changes_alone
    document = KdlDocument.parse("a 1\nb 2\n")
    yielded = document.each.to_a

    yielded.first.set_name("z")

    assert_equal "z 1\n", yielded.first.to_s
    assert_equal "a 1\nb 2\n", document.to_s
  end

  # The crate's canonical_clear_fmt test for a node (src/node.rs:906-919).
  def test_a_nodes_clear_format_recursive_clears_its_entries_and_children
    left = KdlNode.parse(<<~KDL.chomp)
      node /-"commented" param_name=103.000 {
                  // This is a nested node
                  nested 1 2 3
              }
    KDL
    right = KdlNode.parse("node param_name=103.0 { nested 1 2 3; }")

    refute_equal left, right
    assert_nil left.clear_format_recursive
    right.clear_format_recursive

    assert_equal left.to_s, right.to_s
  end

  def test_set_name_and_set_ty_take_what_an_identifier_converts_from
    node = KdlNode.parse("(t)a 1")

    assert_nil node.set_name("b")
    assert_nil node.set_ty(KdlIdentifier.from("u"))

    assert_equal "(u)b 1", node.to_s
    assert_raises(TypeError) { node.set_name(:c) }
    assert_raises(TypeError) { node.set_ty(nil) }
  end

  # set_name stores a copy, so a later change to the caller's identifier
  # does not reach the node, as Rust's move leaves nothing aliased.
  def test_set_name_stores_a_copy_of_the_identifier
    node = KdlNode.parse("a")
    name = KdlIdentifier.from("b")

    node.set_name(name)
    name.set_value("c")

    assert_equal "b", node.name.value
  end

  def test_set_children_stores_a_copy_and_clear_children_removes_them
    node = KdlNode.parse("a")
    children = KdlDocument.parse("b; c")

    assert_nil node.set_children(children)
    children.clear_format_recursive

    assert_equal %w[b c], node.children.nodes.map { |child| child.name.value }
    assert_raises(TypeError) { node.set_children("b") }
    assert_nil node.clear_children
    assert_nil node.children
    assert_equal "a", node.to_s
  end

  def test_a_nodes_format_methods_set_clear_and_autoformat_it
    node = KdlNode.parse("  a   1  ")
    format = Kdl::KdlNodeFormat.new("// lead\n", "", "", "", "", "", ";", "")

    assert_nil node.set_format(format)
    assert_equal format, node.format
    assert_equal "// lead\na   1;", node.to_s
    assert_raises(TypeError) { node.set_format(Kdl::KdlDocumentFormat.default) }
    assert_nil node.clear_format
    assert_nil node.format
    assert_nil node.autoformat
    assert_equal "a 1\n", node.to_s
    assert_nil KdlNode.parse("a { // c\n b }").autoformat_no_comments
  end

  def test_a_nodes_span_ensure_v2_and_clear
    node = KdlNode.parse(%(a "b" key="c"))

    assert_nil node.set_span(1..2)
    assert_equal 1...3, node.span
    assert_nil node.ensure_v2
    assert_equal "a b key=c", node.to_s
    assert_nil node.clear
    assert_predicate node, :is_empty
    assert_equal "a", node.to_s
  end

  def test_a_frozen_node_refuses_every_change
    node = KdlNode.parse("a 1").freeze
    calls = [
      [:set_name, "b"],
      [:set_ty, "t"],
      [:set_span, 1],
      [:set_children, KdlDocument.parse("")],
      [:clear_children],
      [:set_format, Kdl::KdlNodeFormat.default],
      [:clear_format],
      [:clear_format_recursive],
      [:autoformat],
      [:autoformat_no_comments],
      [:ensure_v2],
      [:clear],
]

    calls.each do |name, *arguments|
      error = assert_raises(FrozenError, name.to_s) { node.public_send(name, *arguments) }
      assert_same node, error.receiver
    end
    assert_equal "a 1", node.to_s
  end

  # The crate's reset_value_repr test (src/entry.rs:507-516).
  def test_clear_format_resets_an_entrys_value_to_its_default_text
    left = KdlEntry.parse("   name=1.03e2")
    right = KdlEntry.parse("   name=103.0")

    refute_equal left, right
    assert_nil left.clear_format
    right.clear_format

    assert_equal left, right
  end

  # A parsed entry keeps the text its value was read as, and prints it
  # after set_value until its format is cleared (src/entry.rs:404-448).
  def test_an_entrys_name_value_and_type_take_what_their_types_convert_from
    entry = KdlEntry.parse("1")

    assert_nil entry.set_name("key")
    assert_nil entry.set_value("text")
    assert_nil entry.set_ty("t")
    assert_equal KdlValue::String.new("text"), entry.value
    assert_equal "key=(t)1", entry.to_s
    entry.clear_format

    assert_equal "key=(t)text", entry.to_s
    entry.set_value(KdlValue::Integer.new(2))

    assert_equal KdlValue::Integer.new(2), entry.value
    assert_nil entry.set_name(nil)
    assert_nil entry.name
    assert_raises(TypeError) { entry.set_value(:x) }
    assert_raises(TypeError) { entry.set_name(1) }
  end

  def test_an_entrys_format_methods
    entry = KdlEntry.parse(" key=0x10")
    format = entry.format

    assert_nil entry.keep_format
    assert entry.format.autoformat_keep
    assert_nil entry.autoformat
    assert_equal " key=0x10", entry.to_s
    assert_nil entry.set_format(format)
    assert_equal format, entry.format
    assert_raises(TypeError) { entry.set_format(format.with(autoformat_keep: nil)) }
    entry.clear_format

    assert_nil entry.format
    assert_nil entry.set_span(4...6)
    assert_equal 4...6, entry.span
  end

  # An entry's format, unless kept, goes entirely when autoformatted
  # (src/entry.rs:173-196), and ensure_v2 rewrites a quoted plain string.
  def test_an_entrys_autoformat_and_ensure_v2
    entry = KdlEntry.parse(%( "plain"))
    formatted = entry.dup

    assert_nil entry.ensure_v2
    assert_equal " plain", entry.to_s
    formatted.autoformat

    assert_nil formatted.format
    assert_equal "plain", formatted.to_s
  end

  def test_a_frozen_entry_refuses_every_change
    entry = KdlEntry.parse("1").freeze
    calls = [
      [:set_name, "a"],
      [:set_value, 2],
      [:set_ty, "t"],
      [:set_span, 1],
      [:set_format, Kdl::KdlEntryFormat.default],
      [:clear_format],
      [:keep_format],
      [:autoformat],
      [:ensure_v2],
]

    calls.each do |name, *arguments|
      error = assert_raises(FrozenError, name.to_s) { entry.public_send(name, *arguments) }
      assert_same entry, error.receiver
    end
    assert_equal "1", entry.to_s
  end

  # A copy shares its original's native value until either changes, and
  # Ruby 4.1 copies one for another Ractor through these hooks; each is
  # driven here on every Ruby, since a Ractor's copy calls only one of them.
  def test_the_native_copy_hooks_share_a_value_until_it_changes
    document = KdlDocument.parse("a 1\n")
    native = document.__send__(:native)
    snapshot = native.__send__(:_dump_data)
    copy = native.class.allocate
    copy.__send__(:_load_data, snapshot)
    received = KdlDocument.__send__(:wrap, copy)

    assert_predicate snapshot, :frozen?
    document.clear_format_recursive

    assert_equal "a 1\n", received.to_s
    assert_raises(TypeError) { snapshot.__send__(:_dump_data) }
    assert_raises(TypeError) { Marshal.dump(document) }
    native = Kdl.const_get(:Native)
    assert_raises(TypeError) { native::Node.allocate.__send__(:_load_data, snapshot) }
    assert_raises(TypeError) { native::Node.allocate.dup }
  end
end
