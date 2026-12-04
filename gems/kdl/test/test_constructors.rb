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
# SPDX-SnippetComment: the build_and_format test of kdl 6.7.1
#   tests/formatting.rs:3-27 and the insert-node example,
#   examples/insert-node.rs:5-41, ported
#++

# The constructors kdl 6.7.1 has: `KdlDocument::new` and its `Default`
# (src/document.rs:46, 59), `KdlNode::new` (src/node.rs:56), and
# `KdlEntry::new` and `new_prop` (src/entry.rs:43, 131).
class TestConstructors < Minitest::Test
  include KdlSuite

  KdlNode = Ferro::Kdl::KdlNode
  KdlEntry = Ferro::Kdl::KdlEntry
  KdlValue = Ferro::Kdl::KdlValue
  KdlIdentifier = Ferro::Kdl::KdlIdentifier

  class NamedDocument < KdlDocument; end
  class NamedNode < KdlNode; end
  class NamedEntry < KdlEntry; end

  # The crate's formatting test: three nested nodes made with KdlNode::new,
  # which a document holds, print as autoformat lays them out.
  def test_the_crates_build_and_format
    c = KdlNode.new("c")
    c.ensure_children { nil }
    b = KdlNode.new("b")
    b.ensure_children { |children| children.nodes_mut { |nodes| nodes << c } }
    a = KdlNode.new("a")
    a.ensure_children { |children| children.nodes_mut { |nodes| nodes << b } }
    document = KdlDocument.new
    document.nodes_mut { |nodes| nodes << a }
    document.autoformat

    assert_equal "a {\n    b {\n        c {\n        }\n    }\n}\n", document.to_s
  end

  # The crate's insert-node example, with the node made by KdlNode::new
  # from an identifier, as the example does.
  def test_the_crates_insert_node_example
    document = KdlDocument.parse("\nwords {\n    apple  // one a day keeps the doctor away\n    orange\n}\n    ")

    document.get_mut("words") do |words|
      words.ensure_children do |children|
        children.nodes_mut do |nodes|
          nodes << KdlNode.new(KdlIdentifier.from("banana"))
          nodes.sort_by! { |node| node.name.value }
        end
      end
      words.autoformat
    end

    assert_equal "words {\n    apple\n    banana\n    orange\n}\n    ", document.to_s
  end

  def test_a_document_is_new_and_empty_and_yours
    document = KdlDocument.new

    refute_predicate document, :frozen?
    assert_equal "", document.to_s
    assert_equal 0, document.len
    assert_predicate document, :is_empty
    assert_equal 0...0, document.span
    assert_nil document.format
    document.nodes_mut { |nodes| nodes << KdlNode.new("a") }

    assert_equal "a\n", document.to_s
  end

  def test_a_documents_default_is_what_new_makes
    document = KdlDocument.default

    refute_predicate document, :frozen?
    assert_equal KdlDocument.new, document
    refute_same KdlDocument.new, document
  end

  def test_a_documents_constructors_answer_an_instance_of_the_receiver
    [NamedDocument, Class.new(KdlDocument)].each do |subclass|
      assert_instance_of subclass, subclass.new
      assert_instance_of subclass, subclass.default
      refute_predicate subclass.new, :frozen?
      refute_predicate subclass.default, :frozen?
      assert_equal "", subclass.default.to_s
    end
    assert_instance_of KdlDocument, KdlDocument.new
  end

  def test_a_documents_constructors_take_no_argument
    assert_raises(ArgumentError) { KdlDocument.new(1) }
    assert_raises(ArgumentError) { KdlDocument.default(1) }
  end

  def test_a_node_is_new_with_a_name_and_yours
    node = KdlNode.new("a")

    refute_predicate node, :frozen?
    assert_equal KdlIdentifier.from("a"), node.name
    assert_nil node.ty
    assert_empty node.entries
    assert_nil node.children
    assert_equal 0...0, node.span
    assert_equal "\n", node.format.trailing
    assert_equal "a\n", node.to_s
    node.push(1)

    assert_equal "a 1\n", node.to_s
  end

  def test_a_node_takes_what_identifier_from_takes
    assert_equal KdlIdentifier.from("a b"), KdlNode.new("a b").name
    assert_equal "\"a b\"\n", KdlNode.new("a b").to_s
    identifier = KdlIdentifier.parse("x")

    assert_equal identifier, KdlNode.new(identifier).name
    [nil, 1, :a, ["a"]].each do |name|
      assert_raises(TypeError, name.inspect) { KdlNode.new(name) }
    end
    assert_raises(ArgumentError) { KdlNode.new }
    assert_raises(ArgumentError) { KdlNode.new("a", "b") }
  end

  def test_a_nodes_constructor_answers_an_instance_of_the_receiver
    [NamedNode, Class.new(KdlNode)].each do |subclass|
      node = subclass.new("a")

      assert_instance_of subclass, node
      refute_predicate node, :frozen?
      assert_equal "a\n", node.to_s
    end
  end

  def test_a_node_and_an_entry_have_no_default
    refute_respond_to KdlNode, :default
    refute_respond_to KdlEntry, :default
  end

  def test_an_entry_is_new_with_a_value_and_yours
    entry = KdlEntry.new(1)

    refute_predicate entry, :frozen?
    assert_equal KdlValue.from(1), entry.value
    assert_nil entry.name
    assert_nil entry.ty
    assert_nil entry.format
    assert_equal 0...0, entry.span
    assert_equal "1", entry.to_s
  end

  def test_an_entry_takes_what_value_from_takes
    { 1 => "1", 1.5 => "1.5", "a b" => "\"a b\"", true => "#true", false => "#false", nil => "#null" }.each do |value, text|
      assert_equal text, KdlEntry.new(value).to_s, value.inspect
    end
    assert_equal KdlValue.from(1), KdlEntry.new(KdlValue.from(1)).value
    assert_equal KdlValue::Null, KdlEntry.new(KdlValue::Null).value
    [:a, [1], {}, KdlEntry.new(1)].each do |value|
      assert_raises(TypeError, value.inspect) { KdlEntry.new(value) }
    end
    assert_raises(ArgumentError) { KdlEntry.new }
    assert_raises(ArgumentError) { KdlEntry.new(1, 2) }
  end

  def test_a_property_is_new_with_a_key_and_a_value
    entry = KdlEntry.new_prop("key", "a b")

    refute_predicate entry, :frozen?
    assert_equal KdlIdentifier.from("key"), entry.name
    assert_equal KdlValue.from("a b"), entry.value
    assert_nil entry.ty
    assert_nil entry.format
    assert_equal 0...0, entry.span
    assert_equal "key=\"a b\"", entry.to_s
  end

  def test_a_property_takes_what_identifier_from_and_value_from_take
    identifier = KdlIdentifier.parse("k")

    assert_equal identifier, KdlEntry.new_prop(identifier, nil).name
    assert_equal KdlValue::Null, KdlEntry.new_prop("k", nil).value
    assert_equal KdlValue.from(2), KdlEntry.new_prop("k", KdlValue.from(2)).value
    [nil, 1, :k, ["k"]].each do |key|
      assert_raises(TypeError, key.inspect) { KdlEntry.new_prop(key, 1) }
    end
    assert_raises(TypeError) { KdlEntry.new_prop("k", :v) }
    assert_raises(ArgumentError) { KdlEntry.new_prop("k") }
  end

  def test_an_entrys_constructors_answer_an_instance_of_the_receiver
    [NamedEntry, Class.new(KdlEntry)].each do |subclass|
      assert_instance_of subclass, subclass.new(1)
      assert_instance_of subclass, subclass.new_prop("k", 1)
      refute_predicate subclass.new(1), :frozen?
      refute_predicate subclass.new_prop("k", 1), :frozen?
      assert_equal "k=1", subclass.new_prop("k", 1).to_s
    end
  end

  def test_what_constructors_make_prints_as_the_parsed_text_does_after_autoformat
    node = KdlNode.new("n")
    node.push(KdlEntry.new(1))
    node.push(KdlEntry.new_prop("k", "v"))
    node.autoformat

    assert_equal KdlNode.parse("n 1 k=v").tap(&:autoformat).to_s, node.to_s
  end
end

#--
# SPDX-SnippetEnd
#++
