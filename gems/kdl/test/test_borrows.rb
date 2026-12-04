# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The crate's &mut accessors on a node and an entry, as the decision on
# setdef/Ferro#273 has them (doc/contributors/design/gems/kdl.md,
# "Borrows"). An accessor to a value the gem wraps in a class, or to a
# Vec, yields a copy that is the caller's, unfrozen, and stores it back and
# freezes it when the block ends, however it ends. An accessor to a place
# Ruby holds as a frozen value yields that value and stores what the block
# answers. Without a block each answers a frozen copy, and while a block
# runs, every other change to the receiver raises RuntimeError.
class TestBorrows < Minitest::Test
  include KdlSuite

  KdlNode = Ferro::Kdl::KdlNode
  KdlEntry = Ferro::Kdl::KdlEntry
  KdlIdentifier = Ferro::Kdl::KdlIdentifier
  KdlValue = Ferro::Kdl::KdlValue

  def test_entries_mut_lends_the_callers_own_array_and_stores_it
    node = KdlNode.parse("a 1 key=2")
    lent = nil

    answer = node.entries_mut do |entries|
      lent = entries
      refute_predicate entries, :frozen?
      refute_predicate entries.first, :frozen?
      entries.first.set_value(5)
      entries.first.clear_format
      entries << KdlEntry.parse(" 9")
      :done
    end

    assert_equal :done, answer
    assert_equal "a 5 key=2 9", node.to_s
    assert_predicate lent, :frozen?
    assert lent.all?(&:frozen?)
    assert_raises(FrozenError) { lent.first.set_value(6) }
  end

  # Without a block an accessor answers a frozen copy, so a chain that
  # reads like Rust's raises where it would change a copy and lose it.
  def test_without_a_block_each_accessor_answers_a_frozen_copy
    node = KdlNode.parse("(t)a 1 key=2 { b }")
    entry = KdlEntry.parse("key=(u)1")

    [
      node.name_mut,
      node.ty_mut,
      node.entries_mut,
      node.entries_mut.first,
      node.entry_mut("key"),
      node.get_mut(0),
      node.children_mut,
      node.format_mut,
      entry.name_mut,
      entry.ty_mut,
      entry.value_mut,
      entry.format_mut,
].each { |copy| assert_predicate copy, :frozen? }
    assert_raises(FrozenError) { node.entries_mut.push(KdlEntry.parse("3")) }
    assert_raises(FrozenError) { node.entry_mut("key").set_value(3) }
    assert_equal "(t)a 1 key=2 { b }", node.to_s
  end

  # A change through two levels of blocks reaches the node: the entry's
  # block stores the identifier, and the node's block stores the entry.
  def test_a_nested_edit_through_two_block_levels_reaches_the_node
    node = KdlNode.parse("a key=1")

    node.entry_mut("key") do |entry|
      entry.name_mut do |name|
        name.set_value("renamed")
        name.clear_format
      end
      entry.set_value(2)
      entry.clear_format
    end

    assert_equal "a renamed=2", node.to_s
    assert_nil node.entry("key")
  end

  # However the block ends, the copy is stored: a raise propagates after
  # the store, and break answers its value after it.
  def test_the_copy_is_stored_when_the_block_raises_or_breaks
    node = KdlNode.parse("a 1")

    error = assert_raises(RuntimeError) do
      node.name_mut do |name|
        name.set_value("b")
        name.clear_format
        raise "stopped"
      end
    end

    assert_equal "stopped", error.message
    assert_equal "b", node.name.value
    broken = node.entries_mut do |entries|
      entries.clear
      break :left
    end

    assert_equal :left, broken
    assert_equal "b", node.to_s
  end

  # While a block runs, a change to its lender raises, as Ruby's Hash does
  # for a key added while it iterates, rather than being lost when the copy
  # is stored over it; another accessor is a change too. Each lender in a
  # nested edit refuses changes until its own block ends.
  def test_a_change_to_the_lender_while_its_block_runs_raises_runtime_error
    node = KdlNode.parse("a key=1")
    errors = []

    node.entry_mut("key") do |entry|
      errors << assert_raises(RuntimeError) { node.set_name("b") }
      errors << assert_raises(RuntimeError) { node.entries_mut { |_entries| nil } }
      entry.name_mut do |_name|
        errors << assert_raises(RuntimeError) { entry.set_value(2) }
      end
      entry.set_value(3)
    end
    node.set_name("c")

    assert_equal (["can't change the receiver of Ferro::Kdl::KdlNode#entry_mut during its block"] * 2) +
      ["can't change the receiver of Ferro::Kdl::KdlEntry#name_mut during its block"], errors.map(&:message)
    assert_equal "c", node.name.value
    assert_equal KdlValue::Integer.new(3), node["key"]
  end

  # The refusal holds across threads: a change another thread makes while
  # the block runs raises there.
  def test_another_threads_change_while_the_block_runs_raises_runtime_error
    node = KdlNode.parse("a 1")
    started = Thread::Queue.new
    tried = Thread::Queue.new
    changer = Thread.new do
      started.pop
      node.set_name("b")
    rescue RuntimeError => error
      error
    ensure
      tried << true
    end

    node.entries_mut do |entries|
      started << true
      tried.pop
      entries.clear
    end

    assert_instance_of RuntimeError, changer.value
    assert_equal "a", node.to_s
  end

  def test_an_accessor_to_nothing_answers_nil_and_yields_nothing
    node = KdlNode.parse("a 1")
    entry = KdlEntry.parse("1")
    called = false

    assert_nil(node.entry_mut("missing") { called = true })
    assert_nil(node.get_mut(4) { called = true })
    assert_nil(entry.name_mut { called = true })
    assert_nil(entry.ty_mut { called = true })
    entry.clear_format

    assert_nil(entry.format_mut { called = true })
    refute called
    node.set_name("b")

    assert_equal "b 1", node.to_s
  end

  # An Option place yields what it holds, nil included, and stores what
  # the block answers: the place's type, or nil for None.
  def test_ty_mut_and_children_mut_store_what_the_block_answers
    node = KdlNode.parse("(t)a { b }")

    assert_equal "t", node.ty_mut { |ty| ty }.value
    node.ty_mut { KdlIdentifier.from("u") }

    assert_equal "(u)a { b }", node.to_s
    node.ty_mut { nil }
    node.children_mut do |children|
      assert_predicate children, :frozen?
      KdlDocument.parse("c")
    end

    assert_equal "a {c}", node.to_s
    node.children_mut { nil }

    assert_equal "a", node.to_s
  end

  # A frozen-value place takes exactly its type, as Rust's assignment
  # through `&mut` does: a TypeError stores nothing and ends the loan.
  def test_a_frozen_value_place_refuses_another_class
    node = KdlNode.parse("(t)a 1 { b }")

    assert_raises(TypeError) { node.ty_mut { "u" } }
    assert_raises(TypeError) { node.get_mut(0) { 2 } }
    assert_raises(TypeError) { node.children_mut { "c" } }
    assert_raises(TypeError) { node.format_mut { Kdl::KdlDocumentFormat.default } }
    assert_equal "(t)a 1 { b }", node.to_s
    node.set_name("z")

    assert_equal "(t)z 1 { b }", node.to_s
  end

  def test_get_mut_and_format_mut_store_the_value_the_block_answers
    node = KdlNode.parse("a 1 key=2;")

    assert_equal KdlValue::Integer.new(3), node.get_mut("key") { KdlValue::Integer.new(3) }
    node.format_mut { |format| format.with(terminator: "\n") }

    assert_equal KdlValue::Integer.new(3), node["key"]
    assert_equal "\n", node.format.terminator
  end

  def test_ensure_children_makes_children_and_lends_them
    node = KdlNode.parse("a")

    assert_equal "", node.ensure_children.to_s
    assert_predicate node.ensure_children, :frozen?
    lent = nil
    node.ensure_children do |children|
      lent = children
      refute_predicate children, :frozen?
      children.set_format(Kdl::KdlDocumentFormat.new(leading: " ", trailing: " "))
    end

    assert_predicate lent, :frozen?
    assert_equal Kdl::KdlDocumentFormat.new(leading: " ", trailing: " "), node.children.format
    assert_raises(FrozenError) { KdlNode.parse("b").freeze.ensure_children }
  end

  def test_a_copy_of_another_class_is_refused_and_the_node_stays_as_it_was
    node = KdlNode.parse("a 1")

    assert_raises(TypeError) { node.entries_mut { |entries| entries << "2" } }
    assert_equal "a 1", node.to_s
    error = assert_raises(ArgumentError) do
      node.entries_mut do |entries|
        entries << :wrong
        raise ArgumentError, "the block's own"
      end
    end

    assert_equal "the block's own", error.message
    node.set_name("b")

    assert_equal "b 1", node.to_s
  end

  def test_a_frozen_lender_refuses_a_block
    node = KdlNode.parse("a 1").freeze

    error = assert_raises(FrozenError) { node.entries_mut { |_entries| nil } }
    assert_same node, error.receiver
    assert_raises(FrozenError) { node.name_mut { |_name| nil } }
  end

  def test_an_entrys_accessors
    entry = KdlEntry.parse("key=(t)1")

    entry.value_mut do |value|
      assert_predicate value, :frozen?
      KdlValue::String.new("v")
    end
    entry.ty_mut do |ty|
      ty.set_value("u")
      ty.clear_format
    end
    entry.format_mut { |format| format.with(value_repr: "\"v\"") }

    assert_equal KdlValue::String.new("v"), entry.value
    assert_equal "key=(u)\"v\"", entry.to_s
    assert_raises(TypeError) { entry.value_mut { "w" } }
    assert_raises(TypeError) { entry.format_mut { |format| format.with(autoformat_keep: nil) } }
    entry.name_mut do |name|
      name.set_value("k")
      name.clear_format
    end

    assert_equal "k=(u)\"v\"", entry.to_s
  end

  # Each store the native layer runs refuses a frozen native value, as
  # every change does, whatever the Ruby side checked before it, so no
  # Ruby object that shares a frozen native value can change it. The
  # gem's objects freeze theirs whenever they freeze; these are frozen
  # alone, which only the test can do.
  def test_each_store_refuses_a_frozen_native_value
    native = Kdl.const_get(:Native)
    document = KdlDocument.parse("a 1").__send__(:native).freeze
    node = KdlNode.parse("a 1").__send__(:native).freeze
    entry = KdlEntry.parse("key=1").__send__(:native)
    name = KdlIdentifier.from("b").__send__(:native)
    stores = [
      -> { native.document_return_nodes(document, []) },
      -> { native.node_return_name(node, name) },
      -> { native.node_return_entry_at(node, 0, entry) },
      -> { native.node_return_retained(node, [false]) },
      -> { native.entry_return_name(entry.dup.freeze, name) },
    ]

    stores.each { |store| assert_raises(FrozenError, &store) }
    assert_equal "a 1", KdlNode.__send__(:wrap, node).to_s
  end

  # What the crate's compliance test does to each node before it compares
  # (tests/compliance.rs:117-160): string values written again, names'
  # formatting cleared, and repeated properties dropped but the last.
  def test_the_crates_compliance_normalization_of_a_node
    node = KdlNode.parse(%(n "x" #"raw"# key=1 key=2 other=3))

    node.entries_mut do |entries|
      entries.each do |entry|
        text = entry.value.as_string
        entry.value_mut { KdlValue::String.new(text) } if text
      end
    end
    node.name_mut(&:clear_format)
    node.entries_mut do |entries|
      entries.each { |entry| entry.name_mut(&:clear_format) }
      last = entries.each_with_index.to_h { |entry, index| [entry.name&.value, index] }
      entries.select!.with_index { |entry, index| entry.name.nil? || last[entry.name.value] == index }
    end
    node.autoformat_no_comments

    assert_equal %(n x raw key=2 other=3\n), node.to_s
  end

  # The crate's insert-node example (examples/insert-node.rs), through three
  # levels of blocks: the document lends a node, the node its children, and
  # the children their nodes, which a sort reorders. It prints what the same
  # steps print in Rust (node.rs, the_insert_node_example_prints_this):
  # autoformat drops the comment the example's own output still shows.
  def test_a_document_lends_a_node_its_children_and_their_nodes
    document = KdlDocument.parse("\nwords {\n    apple  // one a day keeps the doctor away\n    orange\n}\n    ")

    document.get_mut("words") do |words|
      words.ensure_children do |children|
        children.nodes_mut do |nodes|
          nodes << KdlNode.parse("banana")
          nodes.sort_by! { |node| node.name.value }
        end
      end
      words.autoformat
    end

    assert_equal "words {\n    apple\n    banana\n    orange\n}\n    ", document.to_s
  end

  def test_a_documents_accessors_without_a_block_answer_frozen_copies
    document = KdlDocument.parse("a 1\n")

    [
      document.get_mut("a"),
      document.get_arg_mut("a"),
      document.nodes_mut,
      document.nodes_mut.first,
      document.format_mut,
].each { |copy| assert_predicate copy, :frozen? }
    assert_nil document.get_mut("z")
    assert_nil(document.get_mut("z") { flunk })
    assert_nil(document.get_arg_mut("z") { flunk })
    assert_raises(FrozenError) { document.nodes_mut << KdlNode.parse("b") }
  end

  def test_get_arg_mut_and_format_mut_store_what_the_block_answers
    document = KdlDocument.parse("count 1\n")

    document.get_arg_mut("count") { |count| KdlValue::Integer.new(count.as_integer + 1) }
    document.format_mut { |format| format.with(leading: "// counts\n") }

    assert_equal KdlValue::Integer.new(2), document.get_arg("count")
    assert_equal "// counts\n", document.format.leading
    assert_raises(TypeError) { document.get_arg_mut("count") { 3 } }
    assert_raises(TypeError) { document.nodes_mut { |nodes| nodes << "b" } }
    assert_equal 1, document.nodes.size
  end

  def test_a_change_to_a_lending_document_raises_runtime_error
    document = KdlDocument.parse("a 1\n")

    error = assert_raises(RuntimeError) do
      document.nodes_mut { |_nodes| document.set_span(1) }
    end

    assert_equal "can't change the receiver of Ferro::Kdl::KdlDocument#nodes_mut during its block", error.message
    document.set_span(2)

    assert_equal 2...2, document.span
  end

  # iter_mut and iter_children_mut (kdl 6.7.1 src/node.rs:534, :546) lend
  # one item at a time, a copy the caller owns, and store it when that call
  # of the block ends, so the next call finds the last one's change stored.
  # The crate has no test of either.
  def test_iter_mut_lends_each_entry_and_stores_it_when_its_call_ends
    node = KdlNode.parse("a 1 key=2 3")
    seen = []
    lent = []

    answer = node.iter_mut do |entry|
      refute_predicate entry, :frozen?
      seen << node.entries.map(&:to_s)
      entry.set_value(entry.value.as_integer * 10)
      entry.clear_format
      lent << entry
    end

    assert_same node, answer
    assert_equal "a 10 key=20 30", node.to_s
    assert_equal [[" 1", " key=2", " 3"], ["10", " key=2", " 3"], ["10", "key=20", " 3"]], seen
    assert(lent.all?(&:frozen?))
  end

  def test_iter_children_mut_lends_each_child_and_stores_it_when_its_call_ends
    node = KdlNode.parse("a { b 1; c 2; }")
    seen = []
    lent = []

    answer = node.iter_children_mut do |child|
      refute_predicate child, :frozen?
      seen << node.children.nodes.map { |sibling| sibling.name.value }
      child.set_name("#{child.name.value}!")
      child.push(KdlEntry.parse(" 9"))
      lent << child
    end

    assert_same node, answer
    assert_equal [%w[b c], %w[b! c]], seen
    assert_equal %w[b! c!], node.children.nodes.map { |child| child.name.value }
    assert_equal [2, 2], node.children.nodes.map(&:len)
    assert(lent.all?(&:frozen?))
  end

  # Without a block each answers what iter and iter_children answer.
  def test_iter_mut_and_iter_children_mut_without_a_block_answer_frozen_copies
    node = KdlNode.parse("a 1 key=2 { b; c; }")

    assert_instance_of KdlNode::EntryIter, node.iter_mut
    assert_equal node.iter.map(&:to_s), node.iter_mut.map(&:to_s)
    assert_instance_of KdlNode::ChildrenIter, node.iter_children_mut
    assert_equal %w[b c], node.iter_children_mut.map { |child| child.name.value }
    assert(node.iter_mut.all?(&:frozen?))
    assert(node.iter_children_mut.all?(&:frozen?))
    assert_raises(FrozenError) { node.iter_mut.first.set_value(3) }
    assert_raises(FrozenError) { node.iter_children_mut.first.set_name("x") }
    assert_equal "a 1 key=2 { b; c; }", node.to_s
  end

  # However a call ends, its item is stored: a raise propagates after the
  # store, and break answers its value after it. The items after it are
  # never lent, and the node is free once the method returns.
  def test_iter_mut_stores_the_item_when_the_block_raises_or_breaks
    node = KdlNode.parse("a 1 2 3")
    calls = 0

    error = assert_raises(RuntimeError) do
      node.iter_mut do |entry|
        calls += 1
        entry.set_value(7)
        entry.clear_format
        raise "stopped"
      end
    end

    assert_equal "stopped", error.message
    assert_equal 1, calls
    assert_equal "a 7 2 3", node.to_s
    broken = node.iter_mut do |entry|
      entry.set_value(8)
      entry.clear_format
      break :left
    end
    node.set_name("b")

    assert_equal :left, broken
    assert_equal "b 8 2 3", node.to_s
  end

  def test_iter_children_mut_stores_the_child_when_the_block_raises_or_breaks
    node = KdlNode.parse("a { b; c; d; }")

    assert_raises(IOError) do
      node.iter_children_mut do |child|
        child.set_name("x")
        raise IOError
      end
    end
    broken = node.iter_children_mut do |child|
      child.set_name("y") if child.name.value == "x"
      break :left unless child.name.value == "x"
    end
    node.set_name("e")

    assert_equal :left, broken
    assert_equal %w[y c d], node.children.nodes.map { |child| child.name.value }
  end

  def test_iter_mut_refuses_a_change_to_the_node_while_its_block_runs
    node = KdlNode.parse("a 1 { b; }")
    messages = []

    node.iter_mut do |_entry|
      messages << assert_raises(RuntimeError) { node.set_name("c") }.message
      messages << assert_raises(RuntimeError) { node.iter_mut { nil } }.message
    end
    node.iter_children_mut do |_child|
      messages << assert_raises(RuntimeError) { node.clear }.message
    end
    node.set_name("d")

    assert_equal (["can't change the receiver of Ferro::Kdl::KdlNode#iter_mut during its block"] * 2) +
      ["can't change the receiver of Ferro::Kdl::KdlNode#iter_children_mut during its block"], messages
    assert_equal "d", node.name.value
  end

  def test_iter_mut_and_iter_children_mut_yield_nothing_when_there_is_nothing_to_lend
    [KdlNode.parse("a"), KdlNode.parse("a {}")].each do |node|
      assert_same node, node.iter_mut { flunk }
      assert_same node, node.iter_children_mut { flunk }
    end
  end

  def test_a_frozen_node_refuses_iter_mut_and_iter_children_mut_blocks
    node = KdlNode.parse("a 1 { b; }").freeze

    assert_same node, assert_raises(FrozenError) { node.iter_mut { flunk } }.receiver
    assert_same node, assert_raises(FrozenError) { node.iter_children_mut { flunk } }.receiver
  end

  def test_iter_children_mut_nests_with_the_childs_own_blocks
    node = KdlNode.parse("a { b 1 { c 2; } }")

    node.iter_children_mut do |child|
      child.iter_children_mut { |grandchild| grandchild.iter_mut { |entry| entry.set_value(5) } }
      child.iter_mut { |entry| entry.set_value(4) }
    end

    assert_equal 4, node.children.nodes.first.get(0).as_integer
    assert_equal 5, node.children.nodes.first.children.nodes.first.get(0).as_integer
  end

  # iter_mut and iter_children_mut lend the node for the whole call, as
  # EntryIterMut holds &mut for the whole iteration, so a change between
  # two items, here from another thread, raises, and no item moves from
  # the index it is lent from.
  def test_iter_mut_holds_the_node_between_items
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
      # An item lent again would be lent without end; the break stops the
      # iteration after more items than the node has.
      node.iter_mut do |entry|
        seen << entry.value.as_integer
        break if seen.size > 3
      end
      node.iter_children_mut do |child|
        seen << child.name.value
        break if seen.size > 5
      end
    end

    assert_equal [1, 2, 3, "b", "c"], seen
    assert_equal [RuntimeError] * 5, refused
    assert_equal "a 1 2 3 { b; c; }", node.to_s
  end

  # A store that raises, as when a TracePoint raises before it runs, still
  # ends the loan, so the node is free to change afterwards.
  def test_a_store_that_raises_ends_the_loan
    stores = {
      node_return_entries: -> (node) { node.entries_mut(&:pop) },
      node_return_value: -> (node) { node.get_mut(0) { |_value| KdlValue::Integer.new(5) } },
      node_return_entry_at: -> (node) { node.iter_mut { |entry| entry.set_value(5) } },
      node_return_retained: -> (node) { node.retain { |_entry| false } },
    }

    stores.each do |store, change|
      node = KdlNode.parse("a 2 1")
      failing = TracePoint.new(:c_call) { |trace| raise IOError, "in the store" if trace.method_id == store }

      assert_raises(IOError) { failing.enable(target_thread: Thread.current) { change.call(node) } }
      node.set_name("b")

      assert_equal "b 2 1", node.to_s
    end
  end

  # An exception another thread raises waits while a store runs, so the
  # store completes, and is raised after it, with the node free to change.
  def test_a_store_completes_before_another_threads_exception
    node = KdlNode.parse("a 1 2")
    main = Thread.current
    late = TracePoint.new(:c_call) do |trace|
      Thread.new { main.raise(IOError, "late") }.join if trace.method_id == :node_return_entries
    end

    error = assert_raises(IOError) { late.enable(target_thread: main) { node.entries_mut(&:pop) } }

    assert_equal "late", error.message
    assert_equal "a 1", node.to_s
    node.set_name("b")

    assert_equal "b 1", node.to_s
  end

  # An exception another thread raises while the loan starts waits until
  # the loan is recorded, so the release after it ends the loan.
  def test_an_exception_while_a_loan_starts_ends_the_loan
    node = KdlNode.parse("a 1")
    main = Thread.current
    early = TracePoint.new(:c_return) do |trace|
      Thread.new { main.raise(IOError, "early") }.join if trace.method_id == :lend
    end

    assert_raises(IOError) { early.enable(target_thread: main) { node.entries_mut { |_entries| flunk } } }
    node.set_name("b")

    assert_equal "b 1", node.to_s
  end

  # A block that freezes its lender leaves its copy unstored, and the
  # store raises FrozenError, as Array#map! does, unless the block is
  # already raising.
  def test_a_lender_frozen_during_its_block_refuses_the_store
    changes = [
      -> (node) { node.entries_mut { |entries| node.freeze && entries.pop } },
      -> (node) { node.get_mut(0) { node.freeze && KdlValue::Integer.new(5) } },
      -> (node) { node.iter_mut { |entry| node.freeze && entry.set_value(5) } },
      -> (node) { node.sort_by { |_left, _right| node.freeze && 0 } },
      -> (node) { node.retain { |_entry| node.freeze && false } },
    ]

    changes.each do |change|
      node = KdlNode.parse("a 2 1")

      assert_same node, assert_raises(FrozenError) { change.call(node) }.receiver
      assert_equal "a 2 1", node.to_s
    end
    node = KdlNode.parse("a 1")

    assert_raises(IOError) { node.entries_mut { node.freeze && raise(IOError) } }
    assert_equal "a 1", node.to_s
  end

  # Kernel#loop rescues StopIteration, so an iteration built on it would
  # swallow one the block raises, which entries_mut lets through, and end
  # quietly with the rest of the items unlent.
  def test_a_stop_iteration_from_a_block_goes_on_as_any_exception_does
    blocks = {
      entries_mut: -> (node) { node.entries_mut { raise StopIteration, "from the block" } },
      iter_mut: -> (node) { node.iter_mut { raise StopIteration, "from the block" } },
      iter_children_mut: -> (node) { node.iter_children_mut { raise StopIteration, "from the block" } },
    }

    blocks.each do |name, call|
      node = KdlNode.parse("a 1 2 { b; c; }")

      assert_equal "from the block", assert_raises(StopIteration, name.to_s) { call.call(node) }.message
      node.set_name("d")

      assert_equal "d 1 2 { b; c; }", node.to_s
    end
  end

  # Ractor.shareable? is true of a stored copy only if the native value
  # under it was frozen too, since a frozen wrapper around a native value
  # that can change is not shareable.
  def test_a_stored_copy_is_shareable_between_ractors
    document = KdlDocument.parse("a 1 { b 2; }")
    copies = []

    document.nodes_mut { |nodes| copies.concat(nodes) }
    document.get_mut("a") { |node| copies << node }
    document.get("a").entries.first.then { |entry| copies << entry }
    node = KdlNode.parse("a 1 key=2")
    node.entries_mut { |entries| copies.concat(entries) }
    node.entry_mut(0) { |entry| copies << entry }
    node.iter_mut { |entry| copies << entry }
    node.name_mut { |name| copies << name }

    refute_empty copies
    copies.each { |copy| assert Ractor.shareable?(copy), copy.inspect }
  end

  # A store reads its copy once, and the copy is frozen before it reads, so
  # another thread holding the copy cannot change it between the read and
  # the freeze, which would leave the frozen copy reading what the node
  # does not hold.
  def test_a_copy_cannot_change_once_a_store_reads_it
    cases = {
      node_return_entries: -> (node, grab) { node.entries_mut { |entries| grab.call(entries.first) } },
      node_return_entry_at: -> (node, grab) { node.iter_mut { |entry| grab.call(entry) } },
      node_return_entry: -> (node, grab) { node.entry_mut(0) { |entry| grab.call(entry) } },
    }

    cases.each do |store, call|
      node = KdlNode.parse("a 1")
      held = nil
      answers = []
      after = TracePoint.new(:c_return) do |trace|
        next unless trace.method_id == store

        answers << Thread.new do
          held.set_value(9)
          :changed
        rescue FrozenError => error
          error.class
        end.value
      end

      after.enable(target_thread: Thread.current) { call.call(node, -> (entry) { held = entry }) }

      assert_equal [FrozenError], answers, store.to_s
      assert_equal "a 1", node.to_s
      assert_equal 1, held.value.as_integer
    end
  end

  # lend refuses a frozen native value itself, as every change does, since
  # the Ruby side checks the wrapper first and a thread can freeze the
  # receiver between that check and the lend.
  def test_lend_refuses_a_frozen_native_value
    native = Kdl.const_get(:Native)
    natives = [
      KdlDocument.parse("a 1").__send__(:native),
      KdlNode.parse("a 1").__send__(:native),
      KdlEntry.parse("key=1").__send__(:native),
    ]

    natives.each do |value|
      value.freeze

      assert_raises(FrozenError) { native.lend(value, "entries_mut") }
    end
    node = KdlNode.__send__(:wrap, natives[1])

    assert_equal "a 1", node.to_s
  end

  # A copy that cannot be stored is left as the block left it: nothing in
  # it is frozen, the caller's own objects included.
  def test_a_refused_copy_is_left_unfrozen
    node = KdlNode.parse("a 1")
    mine = +"2"
    lent = nil

    assert_raises(TypeError) { node.entries_mut { |entries| (lent = entries) << mine } }
    refute_predicate mine, :frozen?
    refute_predicate lent, :frozen?
    assert_equal "a 1", node.to_s
  end
end
