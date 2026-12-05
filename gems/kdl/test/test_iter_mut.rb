# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlNode#iter_mut and #iter_children_mut (kdl 6.7.1 src/node.rs:534, :546),
# whose block gets an EntryIterMut or a ChildrenIterMut, the crate's types
# (:494-525), which work while the block runs, as Rust's iterator works
# while its scope lasts (gems/kdl/docs/contributors/design.md, "Iterating
# with a loan"). The node is lent for the whole block. Each item the
# iterator gives is a copy the caller owns, stored in its place when it
# stops being the current item and, for the last, when the block ends,
# however it ends. The crate has no test of either method.
class TestIterMut < Minitest::Test
  include KdlSuite

  KdlNode = Ferro::Kdl::KdlNode
  KdlEntry = Ferro::Kdl::KdlEntry
  KdlValue = Ferro::Kdl::KdlValue
  EntryIter = Ferro::Kdl::EntryIter
  ChildrenIter = Ferro::Kdl::ChildrenIter
  EntryIterMut = Ferro::Kdl::EntryIterMut
  ChildrenIterMut = Ferro::Kdl::ChildrenIterMut

  CONSUMED = "Ferro::Kdl::EntryIterMut consumed by KdlNode#iter_mut"

  def test_the_block_gets_the_crates_iterator_and_its_answer_is_the_methods
    node = KdlNode.parse("a 1 { b; }")
    kinds = []

    assert_equal :entries, node.iter_mut { |iter| (kinds << iter.class) && :entries }
    assert_equal :children, node.iter_children_mut { |iter| (kinds << iter.class) && :children }
    assert_equal [EntryIterMut, ChildrenIterMut], kinds
    assert(kinds.all? { |kind| kind < Enumerator })
  end

  # next lends the following entry and stores the one it lent before, which
  # then stops being the caller's to change: it is frozen, so a change to
  # it raises rather than being lost.
  def test_next_lends_each_entry_and_stores_the_one_before_it
    node = KdlNode.parse("a 1 2")

    node.iter_mut do |iter|
      first = iter.next
      refute_predicate first, :frozen?
      first.set_value(10)
      first.clear_format

      assert_equal "a 1 2", node.to_s
      second = iter.next

      assert_equal "a 10 2", node.to_s
      assert_predicate first, :frozen?
      assert_raises(FrozenError) { first.set_value(11) }
      second.set_value(20)
      second.clear_format
    end

    assert_equal "a 10 20", node.to_s
  end

  # The item the iterator gave last is stored when the block ends, however
  # it ends, so a caller that stops early loses no change.
  def test_the_last_item_is_stored_when_the_block_ends_however_it_ends
    endings = {
      returns: -> (node) { node.iter_mut { |iter| iter.next.set_value(7) } },
      raises: -> (node) { node.iter_mut { |iter| iter.next.set_value(7) || raise(IOError, "stopped") } },
      breaks: -> (node) { node.iter_mut { |iter| iter.next.set_value(7) || break } },
      throws: -> (node) { catch(:out) { node.iter_mut { |iter| iter.next.set_value(7) || throw(:out) } } },
    }

    endings.each do |ending, call|
      node = KdlNode.parse("a 1 2")
      begin
        call.call(node)
      rescue IOError => error
        assert_equal "stopped", error.message
      end

      assert_equal 7, node.get(0).as_integer, ending.to_s
      node.set_name("b")

      assert_equal 2, node.get(1).as_integer
    end
  end

  # each lends each item to its block and stores it when that call ends, so
  # each call finds the ones before it stored.
  def test_each_lends_each_entry_and_stores_it_when_its_call_ends
    node = KdlNode.parse("a 1 key=2 3")
    seen = []
    lent = []

    node.iter_mut do |iter|
      iter.each do |entry|
        refute_predicate entry, :frozen?
        seen << node.entries.map(&:to_s)
        entry.set_value(entry.value.as_integer * 10)
        entry.clear_format
        lent << entry
      end
    end

    assert_equal "a 10 key=20 30", node.to_s
    assert_equal [[" 1", " key=2", " 3"], ["10", " key=2", " 3"], ["10", "key=20", " 3"]], seen
    assert(lent.all?(&:frozen?))
  end

  # An item each gives is stored as soon as its call ends, a break's
  # included, before anything else moves the iterator.
  def test_each_stores_an_item_as_its_call_ends
    node = KdlNode.parse("a 1 2")

    node.iter_mut do |iter|
      lent = iter.each do |entry|
        entry.set_value(9)
        break entry
      end

      assert_predicate lent, :frozen?
      assert_equal 9, node.get(0).as_integer
    end
  end

  # A next inside each's block stores each's item and takes the iterator
  # on, and the item it answers stays the caller's until it stops being
  # the current one: the end of each's call does not store it.
  def test_a_next_inside_each_takes_the_iterator_on
    node = KdlNode.parse("a 1 2 3")
    following = nil

    node.iter_mut do |iter|
      iter.each do |entry|
        following = iter.next

        assert_predicate entry, :frozen?
        break
      end
      following.set_value(5)

      assert_equal [3], iter.map { |entry| entry.value.as_integer }
    end

    assert_equal [1, 5, 3], node.entries.map { |entry| entry.value.as_integer }
  end

  # each walks from where the iterator stands and moves it, as Rust's for
  # loop over iter.by_ref() does, so no item is lent twice: a second each
  # finds nothing left.
  def test_each_walks_from_where_the_iterator_stands_and_moves_it
    node = KdlNode.parse("a 1 2 3")

    node.iter_mut do |iter|
      assert_equal 1, iter.next.value.as_integer
      assert_equal [2, 3], iter.map { |entry| entry.value.as_integer }
      assert_empty iter.to_a
      assert_raises(StopIteration) { iter.next }
    end
  end

  # Enumerable's methods walk through each, so each item they give is
  # stored as each's call ends: one that holds items past that, as to_a
  # does, holds frozen copies.
  def test_enumerables_methods_lend_through_each
    node = KdlNode.parse("a 1 2 3")

    node.iter_mut do |iter|
      assert_equal [[1, 0]], iter.each_with_index.first(1).map { |entry, index| [entry.value.as_integer, index] }
      held = iter.to_a

      assert_equal [2, 3], held.map { |entry| entry.value.as_integer }
      assert(held.all?(&:frozen?))
    end
    node.iter_mut do |iter|
      iter.select do |entry|
        entry.set_value(5)
        entry.clear_format
      end
    end

    assert_equal "a 5 5 5", node.to_s
  end

  # peek lends the item next will answer, the same object, so a change made
  # to it before next is kept; a peeked item that next never takes is
  # stored when the block ends.
  def test_peek_lends_the_item_next_answers
    node = KdlNode.parse("a 1 2")

    node.iter_mut do |iter|
      peeked = iter.peek

      assert_same peeked, iter.peek
      assert_equal [peeked], iter.peek_values
      peeked.set_value(10)

      assert_same peeked, iter.next
      iter.peek.set_value(20)
    end

    assert_equal [10, 20], node.entries.map { |entry| entry.value.as_integer }
  end

  def test_next_at_the_end_stores_the_last_item_and_raises_stop_iteration
    node = KdlNode.parse("a 1")

    node.iter_mut do |iter|
      last = iter.next_values.first
      last.set_value(5)
      error = assert_raises(StopIteration) { iter.next }

      assert_equal "iteration reached an end", error.message
      assert_predicate last, :frozen?
      assert_equal 5, node.get(0).as_integer
      assert_raises(StopIteration) { iter.peek }
    end
  end

  # The crate's iterator yields each item once and cannot go back, so
  # rewind raises rather than lending an item a second time.
  def test_rewind_raises_type_error
    node = KdlNode.parse("a 1 { b; }")

    node.iter_mut do |iter|
      iter.next
      error = assert_raises(TypeError) { iter.rewind }

      assert_equal "can't rewind Ferro::Kdl::EntryIterMut: kdl's EntryIterMut yields each item once",
        error.message
      assert_raises(StopIteration) { iter.next }
    end
    node.iter_children_mut do |iter|
      error = assert_raises(TypeError) { iter.rewind }

      assert_equal "can't rewind Ferro::Kdl::ChildrenIterMut: kdl's ChildrenIterMut yields each item once",
        error.message
      assert_equal "b", iter.next.name.value
    end
  end

  # debug is the crate's Debug text for its iterator where it stands: past
  # every item lent, next's, each's, and peek's alike, over what the node
  # holds (src/node.rs:494-525).
  def test_debug_is_the_crates_text_past_every_item_lent
    node = KdlNode.parse("a 1 2 { b; c; }")

    node.iter_mut do |iter|
      assert iter.debug.start_with?("EntryIterMut(IterMut([KdlEntry {"), iter.debug
      assert_equal 2, iter.debug.scan("KdlEntry {").size
      iter.peek

      assert_equal 1, iter.debug.scan("KdlEntry {").size
      iter.next
      iter.next

      assert_equal "EntryIterMut(IterMut([]))", iter.debug
    end
    node.iter_children_mut do |iter|
      assert_equal 2, iter.debug.scan("KdlNode {").size
      iter.each { |_child| nil }

      assert_equal "ChildrenIterMut(Some(IterMut([])))", iter.debug
    end
    KdlNode.parse("a").iter_children_mut { |iter| assert_equal "ChildrenIterMut(None)", iter.debug }
  end

  # Once the block ends the iterator is used up, as Rust's is at the end of
  # its scope, and every method raises, as a consumed value's do.
  def test_after_the_block_every_method_raises_io_error
    calls = {
      next: :next.to_proc,
      peek: :peek.to_proc,
      next_values: :next_values.to_proc,
      peek_values: :peek_values.to_proc,
      rewind: :rewind.to_proc,
      size: :size.to_proc,
      debug: :debug.to_proc,
      to_a: :to_a.to_proc,
      feed: -> (iter) { iter.feed(1) },
      each: -> (iter) { iter.each { flunk } },
      with_index: -> (iter) { iter.with_index { flunk } },
      map: -> (iter) { iter.map { flunk } },
    }
    lenders = {
      iter_mut: CONSUMED,
      iter_children_mut: "Ferro::Kdl::ChildrenIterMut consumed by KdlNode#iter_children_mut",
    }

    lenders.each do |method, consumed|
      kept = KdlNode.parse("a 1 2 { b; c; }").__send__(method) { |iter| iter }
      raised = nil
      assert_raises(IOError) do
        KdlNode.parse("a 1 2 { b; c; }").__send__(method) do |iter|
          raised = iter
          raise IOError
        end
      end

      [kept, raised].each do |iter|
        calls.each do |name, call|
          error = assert_raises(IOError, "#{method} #{name}") { call.call(iter) }

          assert_equal consumed, error.message
        end
      end
    end
  end

  # The crate's iterator types are not Clone, so neither is a copy here.
  def test_an_iterator_cannot_be_copied
    node = KdlNode.parse("a 1 { b; }")

    node.iter_mut do |iter|
      error = assert_raises(TypeError) { iter.dup }

      assert_equal "can't copy Ferro::Kdl::EntryIterMut: kdl's EntryIterMut is not Clone", error.message
      assert_raises(TypeError) { iter.clone }
    end
    node.iter_children_mut do |iter|
      assert_raises(TypeError) { iter.dup }
      assert_raises(TypeError) { iter.clone }
    end
  end

  def test_without_a_block_each_answers_frozen_copies
    node = KdlNode.parse("a 1 key=2 { b; c; }")

    assert_instance_of EntryIter, node.iter_mut
    assert_equal node.iter.map(&:to_s), node.iter_mut.map(&:to_s)
    assert_instance_of ChildrenIter, node.iter_children_mut
    assert_equal %w[b c], node.iter_children_mut.map { |child| child.name.value }
    assert(node.iter_mut.all?(&:frozen?))
    assert(node.iter_children_mut.all?(&:frozen?))
    assert_raises(FrozenError) { node.iter_mut.first.set_value(3) }
    assert_equal "a 1 key=2 { b; c; }", node.to_s
  end

  def test_iter_children_mut_lends_each_child_and_stores_it
    node = KdlNode.parse("a { b 1; c 2; d 3; }")
    seen = []

    node.iter_children_mut do |iter|
      first = iter.next
      first.set_name("b!")
      iter.each do |child|
        seen << node.children.nodes.map { |sibling| sibling.name.value }
        child.set_name("#{child.name.value}!")
        child.push(KdlEntry.parse(" 9"))
        break
      end
      iter.next.set_name("d!")
    end

    assert_equal [%w[b! c d]], seen
    assert_equal %w[b! c! d!], node.children.nodes.map { |child| child.name.value }
    assert_equal [1, 2, 1], node.children.nodes.map(&:len)
  end

  def test_an_iterator_over_nothing_lends_nothing
    [KdlNode.parse("a"), KdlNode.parse("a {}")].each do |node|
      node.iter_mut { |iter| assert_raises(StopIteration) { iter.next } }
      node.iter_children_mut { |iter| assert_empty iter.to_a }
    end
  end

  def test_iter_children_mut_nests_with_the_childs_own_iterators
    node = KdlNode.parse("a { b 1 { c 2; } }")

    node.iter_children_mut do |children|
      children.each do |child|
        child.iter_children_mut do |grandchildren|
          grandchildren.each { |grandchild| grandchild.iter_mut { |entries| entries.next.set_value(5) } }
        end
        child.iter_mut { |entries| entries.next.set_value(4) }
      end
    end

    assert_equal 4, node.children.nodes.first.get(0).as_integer
    assert_equal 5, node.children.nodes.first.children.nodes.first.get(0).as_integer
  end

  # The node is lent for the whole block, between items too, so a change
  # to it, from the block or another thread, raises.
  def test_a_change_to_the_node_while_the_block_runs_raises_runtime_error
    node = KdlNode.parse("a 1 2 { b; }")
    messages = []

    node.iter_mut do |iter|
      messages << assert_raises(RuntimeError) { node.set_name("c") }.message
      iter.next
      messages << assert_raises(RuntimeError) { node.iter_mut { nil } }.message
      messages << Thread.new do
        node.clear
      rescue RuntimeError => error
        error.message
      end.value
      iter.each { |_entry| nil }
      messages << assert_raises(RuntimeError) { node.push(3) }.message
    end
    node.iter_children_mut do |_iter|
      messages << assert_raises(RuntimeError) { node.clear }.message
    end
    node.set_name("d")

    assert_equal (["can't change the receiver of Ferro::Kdl::KdlNode#iter_mut during its block"] * 4) +
      ["can't change the receiver of Ferro::Kdl::KdlNode#iter_children_mut during its block"], messages
    assert_equal "d 1 2 { b; }", node.to_s
  end

  # A change another thread tries between two items is refused, and no
  # item moves from the index it is lent from.
  def test_the_node_is_held_between_items
    node = KdlNode.parse("a 1 2 3 { b; c; }")
    refused = []
    change = lambda do
      node.insert(0, 0)
      :changed
    rescue RuntimeError => error
      error.class
    end
    between = TracePoint.new(:c_return) do |trace|
      refused << Thread.new(&change).value if %i[node_return_entry_at node_return_child_at].include?(trace.method_id)
    end
    seen = []

    between.enable(target_thread: Thread.current) do
      node.iter_mut { |iter| iter.each { |entry| seen << entry.value.as_integer } }
      node.iter_children_mut { |iter| iter.each { |child| seen << child.name.value } }
    end

    assert_equal [1, 2, 3, "b", "c"], seen
    assert_equal [RuntimeError] * 5, refused
    assert_equal "a 1 2 3 { b; c; }", node.to_s
  end

  # Two threads that move one iterator at once each get an item of their
  # own: a next that another thread calls while this one lends waits for
  # it, rather than lending the item this one lends.
  def test_two_threads_never_get_the_same_item
    node = KdlNode.parse("a 1 2 3")
    got = []

    node.iter_mut do |iter|
      waiting = nil
      race = TracePoint.new(:c_call) do |trace|
        next unless trace.method_id == :node_entry_owned_at && waiting.nil?

        waiting = Thread.new { iter.next }
        waiting.join(0.2)
      end
      race.enable(target_thread: Thread.current) { got << iter.next }
      got << waiting.value
      got << iter.next
    end

    assert_equal [1, 2, 3], got.map { |entry| entry.value.as_integer }
  end

  def test_a_frozen_node_refuses_the_block
    node = KdlNode.parse("a 1 { b; }").freeze

    assert_same node, assert_raises(FrozenError) { node.iter_mut { flunk } }.receiver
    assert_same node, assert_raises(FrozenError) { node.iter_children_mut { flunk } }.receiver
  end

  # A node frozen during the block refuses each store with FrozenError,
  # whether next or the block's end makes it, and the item it refuses is
  # left unfrozen; a block already raising goes on with its own exception.
  def test_a_node_frozen_during_the_block_refuses_the_stores
    node = KdlNode.parse("a 1 2")
    first = nil
    second = nil

    error = assert_raises(FrozenError) do
      node.iter_mut do |iter|
        first = iter.next
        first.set_value(5)
        node.freeze
        assert_same node, assert_raises(FrozenError) { iter.next }.receiver
        second = iter.peek
        second.set_value(6)
      end
    end

    assert_same node, error.receiver
    assert_equal "a 1 2", node.to_s
    refute_predicate first, :frozen?
    refute_predicate second, :frozen?
    raising = KdlNode.parse("a 1 2")

    assert_raises(IOError) { raising.iter_mut { |iter| iter.next && raising.freeze && raise(IOError) } }
    walked = KdlNode.parse("a 1")

    assert_raises(IOError) { walked.iter_mut { |iter| iter.each { |_entry| walked.freeze && raise(IOError) } } }
    assert_equal "a 1 2", raising.to_s
    assert_equal "a 1", walked.to_s
  end

  # A frozen iterator cannot move, as a frozen Enumerator's next and peek
  # raise, but the block's end still stores what it gave.
  def test_a_frozen_iterator_cannot_move
    node = KdlNode.parse("a 1 2")

    node.iter_mut do |iter|
      iter.next.set_value(5)
      iter.freeze

      %i[next peek to_a].each do |name|
        assert_same iter, assert_raises(FrozenError, name.to_s) { iter.__send__(name) }.receiver
      end
      assert iter.debug.start_with?("EntryIterMut(IterMut([KdlEntry {"), iter.debug
    end

    assert_equal 5, node.get(0).as_integer
  end

  # Kernel#loop rescues StopIteration, so an iteration built on it would
  # swallow one the block raises.
  def test_a_stop_iteration_from_an_each_block_goes_on
    node = KdlNode.parse("a 1 2")

    error = assert_raises(StopIteration) do
      node.iter_mut { |iter| iter.each { |entry| entry.set_value(5) || raise(StopIteration, "from the block") } }
    end

    assert_equal "from the block", error.message
    assert_equal [5, 2], node.entries.map { |entry| entry.value.as_integer }
  end

  # An exception another thread raises waits while next stores, so the
  # store completes and the item next lends is stored when the block ends.
  def test_a_store_completes_before_another_threads_exception
    node = KdlNode.parse("a 1 2")
    main = Thread.current
    late = TracePoint.new(:c_call) do |trace|
      Thread.new { main.raise(IOError, "late") }.join if trace.method_id == :node_return_entry_at
    end
    lent = []

    error = assert_raises(IOError) do
      node.iter_mut do |iter|
        (lent << iter.next).last.set_value(5)
        late.enable(target_thread: main) { (lent << iter.next).last.set_value(6) }
      end
    end

    # The exception arrives as next returns, so the second item, lent and
    # stored as it was, never reaches the caller.
    assert_equal "late", error.message
    assert_equal 1, lent.size
    assert_equal [5, 2], node.entries.map { |entry| entry.value.as_integer }
    node.set_name("b")

    assert_equal "b", node.name.value
  end

  # An exception another thread raises as the block's end stores waits for
  # the store, and the loan still ends once.
  def test_the_last_store_completes_before_another_threads_exception
    node = KdlNode.parse("a 1")
    main = Thread.current
    late = TracePoint.new(:c_call) do |trace|
      Thread.new { main.raise(IOError, "late") }.join if trace.method_id == :node_return_entry_at
    end

    error = assert_raises(IOError) do
      late.enable(target_thread: main) { node.iter_mut { |iter| iter.next.set_value(5) } }
    end

    assert_equal "late", error.message
    node.set_name("b")

    assert_equal 5, node.get(0).as_integer
  end

  # An exception another thread raises once an item has stopped being the
  # current one, and before its store starts, waits for the store, whether
  # next, the end of each's call, or the block's end makes it, so the item
  # is stored and not lost between the two.
  def test_an_item_is_stored_once_it_stops_being_current
    stores = {
      next: lambda do |iter, arm|
        iter.next.set_value(5)
        arm.call
        iter.next
      end,
      each: lambda do |iter, arm|
        iter.each do |entry|
          entry.set_value(5)
          arm.call
          break
        end
      end,
      end: lambda do |iter, arm|
        iter.next.set_value(5)
        arm.call
      end,
    }

    stores.each do |path, store|
      node = KdlNode.parse("a 1 2")
      main = Thread.current
      armed = false
      early = TracePoint.new(:call) do |trace|
        next unless armed && trace.method_id == :writable!

        armed = false
        Thread.new { main.raise(IOError, "early") }.join
      end

      error = assert_raises(IOError, path.to_s) do
        early.enable(target_thread: main) { node.iter_mut { |iter| store.call(iter, -> { armed = true }) } }
      end

      assert_equal "early", error.message
      assert_equal 5, node.get(0).as_integer, path.to_s
      node.set_name("b")
    end
  end

  # A store that raises, as when a TracePoint raises before it runs, still
  # ends the loan, and the item is not stored a second time.
  def test_a_store_that_raises_ends_the_loan
    node = KdlNode.parse("a 2 1")
    stores = 0
    failing = TracePoint.new(:c_call) do |trace|
      next unless trace.method_id == :node_return_entry_at

      stores += 1
      raise IOError, "in the store"
    end

    assert_raises(IOError) do
      failing.enable(target_thread: Thread.current) { node.iter_mut { |iter| iter.next && iter.next } }
    end
    node.set_name("b")

    assert_equal 1, stores
    assert_equal "b 2 1", node.to_s
  end

  # A block suspended in a Fiber keeps the node lent until it is resumed to
  # its end, as Ruby runs the block's ensure only then.
  def test_a_block_suspended_in_a_fiber_holds_the_node_until_it_ends
    node = KdlNode.parse("a 1")
    iterators = node.enum_for(:iter_mut)
    iter = iterators.next
    iter.next.set_value(5)

    assert_raises(RuntimeError) { node.set_name("b") }
    assert_raises(StopIteration) { iterators.next }
    node.set_name("b")

    assert_equal 5, node.get(0).as_integer
    assert_raises(IOError) { iter.next }
  end

  # An external next on an Enumerator over the iterator's each runs each in
  # a Fiber; abandoned, it never ends that call, so the item it gave is
  # stored when the block ends, and resuming it afterwards raises.
  def test_an_item_an_abandoned_fiber_holds_is_stored_when_the_block_ends
    node = KdlNode.parse("a 1 2")
    walker = nil

    node.iter_mut do |iter|
      walker = iter.to_enum
      walker.next.set_value(5)
    end

    assert_equal [5, 2], node.entries.map { |entry| entry.value.as_integer }
    assert_equal CONSUMED, assert_raises(IOError) { walker.next }.message
  end

  # Ractor.shareable? is true of a stored copy only if the native value
  # under it was frozen too.
  def test_a_stored_item_is_shareable_between_ractors
    node = KdlNode.parse("a 1 2 { b; }")
    copies = []

    node.iter_mut do |iter|
      copies << iter.next
      iter.each { |entry| copies << entry }
    end
    node.iter_children_mut { |iter| copies << iter.next }

    assert_equal 3, copies.size
    copies.each { |copy| assert Ractor.shareable?(copy), copy.inspect }
  end
end
