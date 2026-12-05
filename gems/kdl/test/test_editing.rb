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
# SPDX-SnippetComment: tests ported from kdl 6.7.1 src/node.rs:952-1022
#++

# The methods that add, remove, keep, and sort a node's entries, its
# IndexMut, and KdlEntry.from, with the inputs the crate panics on refused
# first (gems/kdl/docs/contributors/design.md, "Editing entries").
class TestEditing < Minitest::Test
  include KdlSuite

  KdlNode = Ferro::Kdl::KdlNode
  KdlEntry = Ferro::Kdl::KdlEntry
  KdlValue = Ferro::Kdl::KdlValue

  # The crate's indexing test (src/node.rs:952-970).
  def test_the_crates_indexing
    node = KdlNode.new("foo")
    node.push("bar")
    node["foo"] = KdlValue.from(1)

    assert_equal KdlValue.from("bar"), node[0]
    assert_equal KdlValue.from(1), node["foo"]
    node[0] = KdlValue.from(false)
    node["foo"] = KdlValue::Null

    assert_equal KdlValue.from(false), node[0]
    assert_equal KdlValue::Null, node["foo"]
    node.entries_mut do |entries|
      entries << KdlEntry.from(["x", 1])
      entries << KdlEntry.from(["x", 2])
    end

    assert_equal KdlValue.from(2), node["x"]
  end

  # The crate's insertion test (src/node.rs:972-987).
  def test_the_crates_insertion
    node = KdlNode.parse("foo")
    node.push("pos0")
    node.insert("keyword", 6.0)
    node.push("pos1")

    assert_equal 3, node.entries.size
    assert_nil node.insert(0, "inserted0")
    node.insert(2, "inserted1")

    assert_equal 5, node.entries.size
    assert_equal %w[inserted0 pos0 inserted1 pos1], (0..3).map { |index| node[index].as_string }
  end

  # The crate's removal test (src/node.rs:989-1008).
  def test_the_crates_removal
    node = KdlNode.parse("foo")
    node.push("pos0")
    node.insert("keyword", 6.0)
    node.push("pos1")
    node.remove(1)

    assert_equal 2, node.entries.size
    refute_nil node.get("keyword")
    assert_nil node.remove("not an existing keyword")
    assert_equal 2, node.entries.size
    removed = node.remove("keyword")

    assert_equal KdlValue.from(6.0), removed.value
    refute_predicate removed, :frozen?
    assert_equal 1, node.entries.size
    node.remove(0)

    assert_empty node.entries
  end

  # The crate's remove_panic test (src/node.rs:1010-1021): the panic is
  # refused first with IndexError and its text, and the node is unchanged.
  def test_the_crates_remove_panic_is_refused_with_index_error
    node = KdlNode.parse("foo")
    node.push("pos0")
    node.insert("keyword", 6.0)
    node.remove(0)

    error = assert_raises(IndexError) { node.remove(0) }
    assert_equal "removal index (is 0) should be < number of index entries (is 0)", error.message
    assert_equal 1, node.entries.size
  end

  def test_insert_answers_the_entry_it_replaced_and_refuses_what_the_crate_panics_on
    node = KdlNode.parse("n 1 key=2")

    replaced = node.insert("key", 3)

    assert_equal " key=2", replaced.to_s
    refute_predicate replaced, :frozen?
    assert_equal KdlValue.from(3), node["key"]
    errors = [
      assert_raises(ArgumentError) { node.insert("key", ["other", 4]) },
      assert_raises(ArgumentError) { node.insert(0, ["named", 4]) },
      assert_raises(IndexError) { node.insert(2, 4) },
    ]

    assert_equal [
      "Property name mismatch",
      "Cannot insert property with name under a numerical key",
      "Insertion index (is 2) should be <= len (is 1)",
], errors.map(&:message)
    assert_equal [KdlValue.from(1), KdlValue.from(3)], node.entries.map(&:value)
  end

  # The crate's remove compares a property's name with the key as two
  # identifiers compare, by the text written too (src/identifier.rs:17-22),
  # so it finds a parsed property only once its name's format is cleared.
  def test_remove_by_key_finds_a_parsed_property_once_its_name_is_cleared
    node = KdlNode.parse("a 1 key=2")

    assert_nil node.remove("key")
    node.entry_mut("key") { |entry| entry.name_mut(&:clear_format) }

    assert_equal " key=2", node.remove("key").to_s
    assert_equal "a 1", node.to_s
  end

  # IndexMut takes exactly a KdlValue, the type the crate's IndexMut lends,
  # refuses an argument the node does not have with IndexError, and adds a
  # property it does not have, as the crate's IndexMut<&str> does.
  def test_index_assignment
    node = KdlNode.parse("n 1")

    node["key"] = KdlValue.from(2)

    assert_equal KdlValue.from(2), node["key"]
    error = assert_raises(IndexError) { node[1] = KdlValue.from(3) }
    assert_equal "Argument out of range.", error.message
    assert_raises(TypeError) { node[0] = 3 }
    assert_raises(TypeError) { node[Ferro::Kdl::NodeKey.from(0)] = KdlValue.from(3) }
    assert_raises(RangeError) { node[-1] = KdlValue.from(3) }
    assert_equal 2, node.entries.size
  end

  def test_push_takes_what_kdl_entry_from_takes
    node = KdlNode.parse("n")

    node.push(1)
    node.push(["key", "v"])
    node.push(KdlEntry.parse(" 0x10"))

    assert_equal "n 1 key=v 0x10", node.to_s
    assert_raises(TypeError) { node.push(:x) }
    assert_raises(ArgumentError) { node.push([1, 2, 3]) }
  end

  def test_kdl_entry_from_makes_an_argument_or_a_property
    assert_equal ["1", KdlValue.from(1)], [KdlEntry.from(1).to_s, KdlEntry.from(1).value]
    assert_equal "a=#true", KdlEntry.from(["a", true]).to_s
    entry = KdlEntry.parse("1")

    assert_same entry, KdlEntry.from(entry)
    refute_predicate KdlEntry.from(1), :frozen?
    assert_raises(TypeError) { KdlEntry.from([1, 2]) }
    subclass = Class.new(KdlEntry)

    assert_instance_of subclass, subclass.from(1)
  end

  # From<T> for T hands a value back, so a subclass given an instance of its
  # base answers an instance of itself, a copy that changes apart from the
  # entry it was made from (translation.md, the row for a class method that
  # makes a value).
  def test_kdl_entry_from_a_base_entry_on_a_subclass_answers_a_copy_in_the_subclass
    subclass = Class.new(KdlEntry)
    entry = KdlEntry.parse("key=1")
    copy = subclass.from(entry)

    assert_instance_of subclass, copy
    assert_equal entry, copy
    copy.set_value(KdlValue.from(2))

    assert_equal KdlValue.from(1), entry.value
    assert_same copy, subclass.from(copy)
    assert_same copy, KdlEntry.from(copy)
  end

  # retain's block gets each entry once, in order, as a frozen copy, and
  # keeps those it answers truthy for.
  def test_retain_keeps_what_the_block_answers_true_for
    node = KdlNode.parse("n 1 2 3 key=4")
    seen = []

    node.retain do |entry|
      seen << entry
      entry.name.nil? && entry.value.as_integer.odd?
    end

    assert_equal "n 1 3", node.to_s
    assert seen.all?(&:frozen?)
    assert_equal 4, seen.size
    assert_raises(ArgumentError) { node.retain }
    assert_raises(ArgumentError) { node.retain(-> (_) { true }) { true } }
    assert_raises(TypeError) { node.retain(1) }
  end

  def test_sort_by_and_sort_by_key_order_the_entries
    node = KdlNode.parse("n 3 1 2")

    assert_nil(node.sort_by { |left, right| left.value.as_integer <=> right.value.as_integer })
    assert_equal "n 1 2 3", node.to_s
    node.sort_by_key { |entry| -entry.value.as_integer }

    assert_equal "n 3 2 1", node.to_s
    node.sort_by(-> (left, right) { left.to_s <=> right.to_s })

    assert_equal "n 1 2 3", node.to_s
  end

  # A block that raises, or answers what Array#sort refuses, leaves the
  # entries as they were, and the node free to change. Each refusal raises
  # what Array#sort and Array#sort_by raise for the same answer.
  def test_a_failed_sort_changes_nothing
    node = KdlNode.parse("n 3 1 2")
    entries = node.entries
    refused = -> (&sort) { assert_raises(ArgumentError, &sort).message }

    assert_raises(RuntimeError) { node.sort_by { |_left, _right| raise "stopped" } }
    assert_equal refused.call { entries.sort { |_left, _right| nil } }, refused.call { node.sort_by { |_left, _right| nil } }
    assert_equal refused.call { entries.sort { |_left, _right| "x" } }, refused.call { node.sort_by { |_left, _right| "x" } }
    keys = [
      refused.call { ["a", 1].sort { |left, right| left <=> right } },
      refused.call { [1, "a"].sort { |left, right| left <=> right } },
    ]

    assert_includes keys, refused.call { node.sort_by_key { |entry| (entry.value.as_integer == 1) ? "a" : 1 } }
    assert_equal "n 3 1 2", node.to_s
    node.clear

    assert_equal "n", node.to_s
  end

  # A comparison may answer anything Array#sort's block may: an Integer of
  # any size by its sign, and any other object by whether it is above or
  # below 0, as Ruby's rb_cmpint reads it.
  def test_a_comparison_answers_what_array_sorts_block_answers
    node = KdlNode.parse("n 3 1 2")
    difference = -> (left, right) { left.value.as_integer - right.value.as_integer }

    node.sort_by { |left, right| difference.call(left, right) * 0.5 }

    assert_equal "n 1 2 3", node.to_s
    node.sort_by { |left, right| -difference.call(left, right) * (2 ** 70) }

    assert_equal "n 3 2 1", node.to_s
    node.sort_by { |left, right| Rational(difference.call(left, right), 3) }

    assert_equal "n 1 2 3", node.to_s
  end

  # A retain whose block raises keeps every entry and leaves the node free
  # to change.
  def test_a_retain_whose_block_raises_changes_nothing
    node = KdlNode.parse("n 1 2")

    assert_raises(IOError) { node.retain { |_entry| raise IOError } }
    node.push(3)

    assert_equal "n 1 2 3", node.to_s
  end

  # A sort moves each entry with the span it was parsed with, though the
  # gem marks each entry's index in its span while the crate sorts.
  def test_a_sort_moves_each_entry_with_its_span
    node = KdlNode.parse("n 3 1 2")
    spans = node.entries.to_h { |entry| [entry.value.as_integer, entry.span] }

    node.sort_by { |left, right| left.value.as_integer <=> right.value.as_integer }

    assert_equal [1, 2, 3].map { |value| spans.fetch(value) }, node.entries.map(&:span)
    node.sort_by_key { |entry| -entry.value.as_integer }

    assert_equal [3, 2, 1].map { |value| spans.fetch(value) }, node.entries.map(&:span)
  end

  # While a block of retain or a sort runs, a change to the node raises.
  def test_a_change_to_the_node_during_a_block_raises_runtime_error
    node = KdlNode.parse("n 2 1")

    error = assert_raises(RuntimeError) { node.sort_by { |_left, _right| node.clear } }
    assert_equal "can't change the receiver of Ferro::Kdl::KdlNode#sort_by during its block", error.message
    assert_raises(RuntimeError) { node.retain { |_entry| node.push(3) } }
    assert_equal "n 2 1", node.to_s
  end

  # std's sort panics for some comparisons that are not a total order; the
  # gem raises ArgumentError with its text, prints nothing, and leaves the
  # entries as they were. Not every such comparison is found, so the test
  # tries seeds until one is, in a child Ruby to read what it printed.
  def test_a_comparison_that_is_not_a_total_order_raises_argument_error
    output, errors, status = run_child(<<~RUBY, CHILD_DEADLINE)
      require "ferro/kdl"
      node = Ferro::Kdl::KdlNode.parse("n " + (0...30).map(&:to_s).join(" "))
      message = (1..500).lazy.filter_map do |seed|
        random = Random.new(seed)
        node.sort_by { |_left, _right| [-1, 1].sample(random:) }
        nil
      rescue ArgumentError => error
        error.message
      end.first
      print message, "|", node.to_s.split.size
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "user-provided comparison function does not correctly implement a total order|31", output
    refute_includes errors, "panicked"
  end

  # A sort inside another's comparison leaves the outer sort as quiet as it
  # was, so the outer one's panic for a comparison that is not a total
  # order prints nothing either.
  def test_a_sort_inside_a_comparison_leaves_the_outer_sort_quiet
    output, errors, status = run_child(<<~RUBY, CHILD_DEADLINE)
      require "ferro/kdl"
      node = Ferro::Kdl::KdlNode.parse("n " + (0...30).map(&:to_s).join(" "))
      message = (1..500).lazy.filter_map do |seed|
        random = Random.new(seed)
        node.sort_by do |_left, _right|
          Ferro::Kdl::KdlNode.parse("m 2 1").sort_by { |left, right| left.value.as_integer <=> right.value.as_integer }
          [-1, 1].sample(random:)
        end
        nil
      rescue ArgumentError => error
        error.message
      end.first
      print message
    RUBY

    assert_predicate status, :success?, errors
    assert_equal "user-provided comparison function does not correctly implement a total order", output
    refute_includes errors, "panicked"
  end
end

#--
# SPDX-SnippetEnd
#++
