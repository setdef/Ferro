# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlNode#iter and #iter_children, Enumerator subclasses for the crate's
# EntryIter and ChildrenIter, and KdlDocument#each, the crate's IntoIterator
# (gems/kdl/docs/contributors/design.md, "Iterators").
class TestIterators < Minitest::Test
  include KdlSuite

  Node = Ferro::Kdl::KdlNode

  # kdl 6.7.1 re-exports the four iterator types at its root (`pub use
  # node::*`, src/lib.rs), so they are Ferro::Kdl's, not KdlNode's.
  def test_the_iterator_classes_are_at_the_crates_path
    %i[EntryIter ChildrenIter EntryIterMut ChildrenIterMut].each do |name|
      klass = Ferro::Kdl.const_get(name, false)

      assert_operator klass, :<, Enumerator
      assert_equal "Ferro::Kdl::#{name}", klass.name
      refute Node.const_defined?(name, false), "KdlNode::#{name} has no counterpart in the crate"
    end
  end

  def test_iter_yields_each_entry_as_a_frozen_copy
    iter = Node.parse("a 1 key=2 3").iter

    assert_kind_of Enumerator, iter
    assert_instance_of Ferro::Kdl::EntryIter, iter
    assert_equal [" 1", " key=2", " 3"], iter.map(&:to_s)
    assert(iter.all?(&:frozen?))
    assert_empty Node.parse("a").iter.to_a
  end

  def test_iter_children_yields_each_child_as_a_frozen_copy
    iter = Node.parse("a { b; c; }").iter_children

    assert_instance_of Ferro::Kdl::ChildrenIter, iter
    assert_equal %w[b c], iter.map { |node| node.name.value }
    assert(iter.all?(&:frozen?))
    assert_empty Node.parse("a").iter_children.to_a
    assert_empty Node.parse("a {}").iter_children.to_a
  end

  # next moves the iterator as Rust's Iterator::next does, and each walks
  # what is left, as a Rust caller's for loop over a used iterator does.
  def test_next_moves_the_iterator_and_each_walks_what_is_left
    iter = Node.parse("a 1 2 3").iter

    assert_equal " 1", iter.peek.to_s
    assert_equal " 1", iter.next.to_s
    assert_equal [" 2", " 3"], iter.map(&:to_s)
    assert_equal [" 2"], iter.next_values.map(&:to_s)
    assert_equal [" 3"], iter.peek_values.map(&:to_s)
    iter.next
    assert_raises(StopIteration) { iter.next }
    assert_raises(StopIteration) { iter.peek }
    assert_equal " 1", iter.rewind.next.to_s
  end

  # debug is the crate's Debug text for its iterator, moved as far as this
  # one (src/node.rs:482-513).
  def test_debug_is_the_crates_text_where_the_iterator_stands
    iter = Node.parse("a 1 2").iter

    assert iter.debug.start_with?("EntryIter(Iter([KdlEntry {"), iter.debug
    assert_equal 2, iter.debug.scan("KdlEntry {").size
    iter.next

    assert_equal 1, iter.debug.scan("KdlEntry {").size
    iter.next

    assert_equal "EntryIter(Iter([]))", iter.debug
    assert_equal "ChildrenIter(None)", Node.parse("a").iter_children.debug
    children = Node.parse("a { b; c; }").iter_children
    children.next
    children.next

    assert_equal "ChildrenIter(Some(Iter([])))", children.debug
  end

  # The text shows the children the iterator has not yielded, whichever
  # one it stands at, not only its two ends.
  def test_debug_shows_the_children_left_partway_through
    children = Node.parse("a { b; c; d; }").iter_children
    left = -> { children.debug.scan(/value: "(\w)"/).flatten }

    assert_equal %w[b c d], left.call
    children.next

    assert_equal %w[c d], left.call
    children.next

    assert_equal %w[d], left.call
    children.rewind

    assert_equal %w[b c d], left.call
  end

  # The crate's iterator types are not Clone, so neither is a copy here.
  def test_an_iterator_cannot_be_copied
    node = Node.parse("a 1 { b; }")

    [node.iter, node.iter_children].each do |iter|
      assert_raises(TypeError) { iter.dup }
      assert_raises(TypeError) { iter.clone }
    end
  end

  # An iterator walks the node as it was when it was made.
  def test_an_iterator_walks_what_it_was_made_from
    document = KdlDocument.parse("a 1 { b; }")
    iter = document.nodes.first.iter

    assert_equal [" 1"], iter.map(&:to_s)
    assert_equal [" 1"], iter.map(&:to_s)
  end

  # IntoIterator for KdlDocument yields the nodes, which the caller owns,
  # and uses nothing up, since Ruby yields copies (src/document.rs:554-561).
  def test_each_yields_each_node_as_the_callers_own_and_keeps_the_document
    document = KdlDocument.parse("a 1\nb { c; }\n")
    yielded = []

    assert_same document, document.each { |node| yielded << node }
    assert_equal %w[a b], yielded.map { |node| node.name.value }
    refute(yielded.any?(&:frozen?))
    assert_equal document.nodes, yielded
    assert_equal "a 1\nb { c; }\n", document.to_s
    enumerator = document.each

    assert_instance_of Enumerator, enumerator
    assert_equal %w[a b], enumerator.map { |node| node.name.value }
    refute_respond_to document, :map
  end
end
