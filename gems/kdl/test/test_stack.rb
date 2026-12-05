# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl recurses once for each level of a document, with no limit, so the gem
# runs each call that recurses on a thread with a large stack, and frees a
# document without recursion (gems/kdl/docs/contributors/design.md, "Stack
# overflow"). Each test runs in a child Ruby, since an overflow ends the
# process or hangs the thread, which would end or stop the suite.
class TestStack < Minitest::Test
  include KdlSuite

  # Deeper than a Ruby thread's 1 MiB stack holds for any of the calls. A
  # Rust thread with a 1 MiB stack runs kdl 6.7.1's parse to about 160
  # levels, and its other calls to at most 10,800 (its Drop, on Linux).
  DEPTH = 12_000

  # Deeper than kdl 6.7.1's Drop reaches on a Ruby thread. A copy 12,000
  # levels deep dropped there whole without overflowing, on Linux, and one
  # 30,000 levels deep overflowed.
  DROP_DEPTH = 30_000

  # An identifier, then a block comment of 20,000 levels, which kdl reads as
  # more of the identifier and then as a value that no terminator follows:
  # the parse recovers from that error through a check that reads the
  # comment recursively, and answers a KdlError.
  COMMENTED = <<~RUBY
    text = 'a/*' + ('*a' * 10_000) + '*/'
    begin
      [PARSE.value]
    rescue Ferro::Kdl::KdlError => error
      [error.class.name]
    end
  RUBY

  CALLS = <<~RUBY
    text = ("a {" * #{DEPTH}) + ("}" * #{DEPTH})
    document = Ferro::Kdl::KdlDocument.parse(text)
    other = Ferro::Kdl::KdlDocument.parse_v2(text)
    [document.to_s == text, document == other, document.hash == other.hash,
      document.debug.scan("KdlNode {").size]
  RUBY

  # A node parsed alone, and one read from a deep document, recurse as a
  # document does.
  NODES = <<~RUBY
    text = ("a {" * #{DEPTH}) + ("}" * #{DEPTH})
    node = Ferro::Kdl::KdlNode.parse(text)
    read = Ferro::Kdl::KdlDocument.parse(text).nodes.first
    [node.to_s == text, node == read, node.hash == read.hash, read.debug.scan("KdlNode {").size]
  RUBY

  def test_a_deep_node_parses_prints_compares_and_hashes_on_the_main_thread
    assert_equal [true, true, true, DEPTH], in_child(NODES)
  end

  def test_a_deep_node_parses_prints_compares_and_hashes_on_another_thread
    assert_equal [true, true, true, DEPTH], in_child("Thread.new { #{NODES} }.value")
  end

  def test_a_deep_document_parses_prints_compares_and_hashes_on_the_main_thread
    assert_equal [true, true, true, DEPTH], in_child(CALLS)
  end

  def test_a_deep_document_parses_prints_compares_and_hashes_on_another_thread
    assert_equal [true, true, true, DEPTH], in_child("Thread.new { #{CALLS} }.value")
  end

  # kdl's parser also recurses once for each star, slash, and run of other
  # characters inside a block comment, so a flat document with a long
  # comment recurses 20,000 levels here, deeper than 8 MiB holds.
  def test_a_document_with_a_long_comment_parses
    printed = in_child("Ferro::Kdl::KdlDocument.parse('/*' + ('*a' * 10_000) + '*/ node').to_s.bytesize")

    assert_equal 20_009, printed
  end

  # A parse that fails to find the end of an identifier reads what follows
  # it as a comment would be read, recursing once for each level.
  def test_an_identifier_followed_by_a_long_comment_is_read_on_the_main_thread
    assert_equal ["Ferro::Kdl::KdlError"], in_child(COMMENTED.sub("PARSE", "Ferro::Kdl::KdlIdentifier.parse(text)"))
  end

  def test_an_identifier_followed_by_a_long_comment_is_read_on_another_thread
    assert_equal ["Ferro::Kdl::KdlError"], in_child("Thread.new { #{COMMENTED.sub('PARSE', 'Ferro::Kdl::KdlIdentifier.from_str(text)')} }.value")
  end

  # A node or an entry parsed alone goes through the parser's recovery from
  # a bad identifier as KdlIdentifier.parse does, so each parses on the
  # large stack too, and answers rather than ending the process.
  def test_a_node_and_an_entry_followed_by_a_long_comment_are_read_on_another_thread
    script = <<~RUBY
      text = 'a/*' + ('*a' * 10_000) + '*/'
      [Ferro::Kdl::KdlNode, Ferro::Kdl::KdlEntry].map do |type|
        type.parse(text).class.name
      rescue Ferro::Kdl::KdlError => error
        error.class.name
      end
    RUBY
    answers = in_child("Thread.new { #{script} }.value")

    assert_equal 2, answers.size
    answers.each { |answer| assert_includes %w[Ferro::Kdl::KdlNode Ferro::Kdl::KdlEntry Ferro::Kdl::KdlError], answer }
  end

  # A change that recurses over a deep document runs on the large stack, and
  # so does the copy a change makes of a deep value read from a document.
  # A change that nests a tree more deeply counts its levels again, so the
  # calls that trust the count run on the large stack too.
  def test_a_change_reaches_a_deep_document_on_another_thread
    changed = in_child(<<~RUBY)
      Thread.new do
        text = ("a {" * #{DEPTH}) + ("}" * #{DEPTH})
        document = Ferro::Kdl::KdlDocument.parse(text)
        document.clear_format_recursive
        read = document.nodes.first.dup
        read.set_name("b")
        node = Ferro::Kdl::KdlNode.parse("top")
        node.set_children(document)
        [read.to_s.start_with?("b {"), node.to_s.scan("{").size, node == node.dup, node.hash == node.dup.hash,
          node.debug.scan("KdlNode {").size]
      end.value
    RUBY

    assert_equal [true, DEPTH + 1, true, true, DEPTH + 1], changed
  end

  # A change copies its argument, or the block's copy, before the check
  # that can refuse it, here a loan's RuntimeError and the FrozenError of a
  # receiver made shareable during its block. The refused copy of a deep
  # document drops without recursion on the calling thread, so the refusal
  # raises as it does for a shallow one, where kdl's own Drop would
  # overflow a Ruby thread's stack.
  def test_a_refused_deep_copy_is_dropped_on_another_thread
    refusals = in_child(<<~RUBY)
      def refused
        yield
        :stored
      rescue RuntimeError, FrozenError => error
        error.class.name
      end
      Thread.new do
        deep = Ferro::Kdl::KdlDocument.parse(("a {" * #{DROP_DEPTH}) + ("}" * #{DROP_DEPTH}))
        node = Ferro::Kdl::KdlNode.parse("top 1")
        [
          refused { node.entries_mut { |_entries| node.set_children(deep) } },
          refused { node.children_mut { Ractor.make_shareable(node); deep } },
          refused do
            lender = Ferro::Kdl::KdlNode.parse("top")
            lender.ensure_children do |children|
              children.nodes_mut { |nodes| nodes << deep.nodes.first }
              Ractor.make_shareable(lender)
            end
          end,
          refused do
            lender = Ferro::Kdl::KdlNode.parse("top { child; }")
            lender.iter_children_mut do |children|
              children.next.set_children(deep)
              Ractor.make_shareable(lender)
            end
          end,
          refused do
            lender = Ferro::Kdl::KdlDocument.parse("top")
            lender.nodes_mut do |nodes|
              nodes << deep.nodes.first
              Ractor.make_shareable(lender)
            end
          end,
        ]
      end.value
    RUBY

    assert_equal ["RuntimeError"] + (["FrozenError"] * 4), refusals
  end

  # A store after nodes_mut, get_mut, children_mut, ensure_children, or
  # iter_children_mut replaces what nests, so it counts the levels again:
  # a shallow lender that stores a deep value then prints on the large
  # stack, where the count it had before would print on a Ruby thread's.
  def test_a_store_of_a_deep_value_counts_the_levels_again
    depths = in_child(<<~RUBY)
      Thread.new do
        deep = Ferro::Kdl::KdlDocument.parse(("a {" * #{DEPTH}) + ("}" * #{DEPTH}))
        nodes = Ferro::Kdl::KdlDocument.parse("top")
        nodes.nodes_mut { |lent| lent << deep.nodes.first }
        node = Ferro::Kdl::KdlDocument.parse("top")
        node.get_mut("top") { |top| top.set_children(deep) }
        children = Ferro::Kdl::KdlNode.parse("top")
        children.children_mut { deep }
        ensured = Ferro::Kdl::KdlNode.parse("top")
        ensured.ensure_children { |made| made.nodes_mut { |lent| lent << deep.nodes.first } }
        iterated = Ferro::Kdl::KdlNode.parse("top { child; }")
        iterated.iter_children_mut { |lent| lent.next.set_children(deep) }
        [nodes, node, children, ensured, iterated].map { |lender| lender.to_s.count("{") }
      end.value
    RUBY

    assert_equal [DEPTH, DEPTH + 1, DEPTH + 1, DEPTH + 1, DEPTH + 2], depths
  end

  # De.from_str parses and deserializes on the large stack into Rust's own
  # tree, then builds Ruby's data from it on the calling thread without
  # recursion, and takes the tree apart without recursion too. So a document
  # deeper than kdl's Drop reaches on a Ruby thread becomes a Hash as deep,
  # which the script walks with a loop, since Hash#== and #inspect recurse.
  DE_DEEP = <<~RUBY
    data = Ferro::Kdl::De.from_str(("a {" * #{DROP_DEPTH}) + ("}" * #{DROP_DEPTH}))
    depth = 0
    while data.is_a?(Hash) && data.keys == ["a"]
      data = data["a"]
      depth += 1
    end
    [depth, data]
  RUBY

  def test_a_deep_document_deserializes_on_the_main_thread
    assert_equal [DROP_DEPTH, {}], in_child(DE_DEEP)
  end

  def test_a_deep_document_deserializes_on_another_thread
    assert_equal [DROP_DEPTH, {}], in_child("Thread.new { #{DE_DEEP} }.value")
  end

  # A wide document builds as many Ruby values in one Hash and one Array.
  def test_a_wide_document_deserializes_on_another_thread
    wide = in_child(<<~RUBY)
      Thread.new do
        text = (0...100_000).map { |index| "n\#{index} \#{index}\\nitem \#{index}\\n" }.join
        data = Ferro::Kdl::De.from_str(text)
        [data.size, data["n99999"], data["item"].size, data["item"].last, data.keys.first(3)]
      end.value
    RUBY

    assert_equal [100_001, 99_999, 100_000, 99_999, %w[n0 item n1]], wide
  end

  # Se walks Ruby's data with a stack of its own, and serializes and prints
  # it on the large stack, where kdl's serializer recurses once a level: run
  # on a Ruby thread instead, it overflowed at 1,000 levels. A value deeper
  # than kdl prints refuses to print with RangeError, as a document does
  # (test_print_width.rb), and its document reads through `debug`, since
  # Hash#== and #inspect recurse.
  SE_DEEP = <<~RUBY
    value = {}
    #{DROP_DEPTH}.times { value = { "a" => value } }
    refused = begin
      Ferro::Kdl::Se.to_string(value)
    rescue RangeError => error
      error.message
    end
    [Ferro::Kdl::Se.to_document(value).debug.scan("KdlNode {").size, refused]
  RUBY

  def test_a_deep_value_serializes_on_the_main_thread
    assert_equal [DROP_DEPTH, "Formatting argument out of range"], in_child(SE_DEEP)
  end

  def test_a_deep_value_serializes_on_another_thread
    assert_equal [DROP_DEPTH, "Formatting argument out of range"], in_child("Thread.new { #{SE_DEEP} }.value")
  end

  # A described type reads and writes as deep as Ruby's data, on the large
  # stack, through a struct that holds an option of itself. Measured on
  # Linux, the read peaked at 275 MB and the write at 141 MB
  # (gems/kdl/docs/contributors/design.md, "serde's data model").
  TYPED_DEEP = <<~RUBY
    Link = Data.define(:a)
    link = [:struct, Link, fields = {}]
    fields[:a] = [:option, link]
    data = Ferro::Kdl::De.from_str(link, ("a {" * #{DROP_DEPTH}) + ("}" * #{DROP_DEPTH}))
    read = 0
    while data.a
      data = data.a
      read += 1
    end
    value = Link.new(a: nil)
    #{DROP_DEPTH}.times { value = Link.new(a: value) }
    [read, Ferro::Kdl::Se.to_document(link, value).debug.scan("KdlNode {").size]
  RUBY

  def test_a_deep_value_of_a_type_reads_and_writes_on_another_thread
    assert_equal [DROP_DEPTH, DROP_DEPTH], in_child("Thread.new { #{TYPED_DEEP} }.value")
  end

  # The most address space a child below may take: Ruby with the gem
  # loaded reserved 452 MB at its peak on Linux, and a refused read 900 MB,
  # with the large stack's 256 MiB and what kdl touched of it.
  CAP = 2 * (1024 ** 3)

  # A type that holds itself through an option and a newtype struct alone,
  # `struct Looped(Option<Box<Looped>>)`, makes kdl read a node of `a 1`
  # again and again, since it hands an option's value and a newtype's
  # from the deserializer that holds them, and no stack holds that. The
  # read stops where the large stack runs short and raises ArgumentError,
  # naming the cycle, whatever the stack of the thread that calls it
  # (ext/ferro_kdl/src/de.rs's tests stop it on stacks of 1 and 8 MiB). It
  # took 0.2 seconds and 291 MB of memory on Linux.
  LOOPED = <<~RUBY
    looped = [:newtype_struct, "Looped"]
    looped << [:option, looped]
    begin
      Ferro::Kdl::De.from_str(looped, "a 1")
    rescue ArgumentError => error
      error.message
    end
  RUBY

  LOOPED_REFUSAL = "cycle: newtype_struct Looped holds option holds newtype_struct Looped, " \
    "which kdl follows deeper than the stack holds"

  def test_a_read_without_end_is_refused_on_the_main_thread
    assert_equal LOOPED_REFUSAL, in_child(LOOPED, cap: CAP)
  end

  def test_a_read_without_end_is_refused_on_another_thread
    assert_equal LOOPED_REFUSAL, in_child("Thread.new { #{LOOPED} }.value", cap: CAP)
  end

  # Where nothing else names the variant of a node's enum, kdl names it by
  # the node and reads the variant's value from the same node
  # (src/de.rs:994-1000), so `enum Wrapped { A(Option<Box<Wrapped>>), B }`
  # reads `A 1 2` without end, though it reads `A { B }` to an end.
  def test_a_read_of_a_variant_named_by_its_node_without_end_is_refused
    refused = in_child(<<~RUBY, cap: CAP)
      Thread.new do
        wrapped = [:enum, "Wrapped", variants = {}]
        variants[:A] = [:newtype, [:option, wrapped]]
        variants[:B] = :unit
        begin
          Ferro::Kdl::De.from_str(wrapped, "A 1 2")
        rescue ArgumentError => error
          error.message
        end
      end.value
    RUBY

    assert_equal "cycle: enum Wrapped::A holds option holds enum Wrapped::A, " \
      "which kdl follows deeper than the stack holds", refused
  end

  # Se's walk hands an option's value and a newtype's to the type they hold,
  # so `Looped` with any value but nil would walk one value without end.
  # The walk is the same each time it reaches a type with a value, so the
  # second time is refused, naming the cycle, before the crate is called.
  def test_a_walk_without_end_is_refused
    refused = in_child(<<~RUBY, cap: CAP)
      looped = [:newtype_struct, "Looped"]
      looped << [:option, looped]
      begin
        Ferro::Kdl::Se.to_string(looped, 1)
      rescue ArgumentError => error
        error.message
      end
    RUBY

    assert_equal "cycle: newtype_struct Looped holds option holds newtype_struct Looped", refused
  end

  # A typed read stops only where the stack runs short, and kdl's parse
  # takes more stack a level than the read: on Linux both a typed and an
  # untyped read reached 43,122 levels, and the parse ended the process at
  # 43,276. This depth is nine tenths of what the 256 MiB stack holds at
  # the 6.4 KB a level a parse takes on every system ("What a level
  # costs").
  PARSE_DEPTH = (256 * (1024 ** 2)) * 9 / 10 / 6_400

  def test_a_deep_value_of_a_type_reads_as_deep_as_a_parse
    read = in_child(<<~RUBY, cap: CAP)
      Thread.new do
        Link = Data.define(:a)
        link = [:struct, Link, fields = {}]
        fields[:a] = [:option, link]
        data = Ferro::Kdl::De.from_str(link, ("a {" * #{PARSE_DEPTH}) + ("}" * #{PARSE_DEPTH}))
        read = 0
        while data.a
          data = data.a
          read += 1
        end
        read
      end.value
    RUBY

    assert_equal PARSE_DEPTH, read
  end

  # kdl's serializer recursed through 225,000 levels of the large stack and
  # ended the process at 250,000 (macOS arm64), so a value nested 300,000
  # levels stops where the stack runs short and raises ArgumentError.
  def test_a_value_deeper_than_the_stack_holds_is_refused
    refused = in_child(<<~RUBY, cap: CAP)
      Thread.new do
        value = {}
        300_000.times { value = { "a" => value } }
        [-> { Ferro::Kdl::Se.to_string(value) }, -> { Ferro::Kdl::Se.to_document(value) }].map do |call|
          call.call
        rescue ArgumentError => error
          error.message
        end
      end.value
    RUBY

    assert_equal ["kdl writes the value deeper than the stack holds"] * 2, refused
  end

  # 2,000 levels print, twice as deep as the serializer reaches on a Ruby
  # thread, and read back through De.from_str as the value written.
  SE_PRINTS = <<~RUBY
    value = 1
    2_000.times { value = { "a" => value } }
    data = Ferro::Kdl::De.from_str(Ferro::Kdl::Se.to_string(value))
    depth = 0
    while data.is_a?(Hash) && data.keys == ["a"]
      data = data["a"]
      depth += 1
    end
    [depth, data]
  RUBY

  def test_a_deep_value_prints_on_another_thread
    assert_equal [2_000, 1], in_child("Thread.new { #{SE_PRINTS} }.value")
  end

  # A wide value is one level of 100,000 nodes, or one node of 100,000
  # arguments.
  def test_a_wide_value_serializes_on_another_thread
    wide = in_child(<<~RUBY)
      Thread.new do
        nodes = Ferro::Kdl::Se.to_string((0...100_000).to_h { |index| ["n\#{index}", index] })
        arguments = Ferro::Kdl::Se.to_string({ "items" => (0...100_000).to_a })
        [nodes.lines.size, nodes.lines.last, arguments.split.size, arguments.split.last]
      end.value
    RUBY

    assert_equal [100_000, "n99999 99999\n", 100_001, "99999"], wide
  end

  # The garbage collector frees a document on whichever thread it runs, here
  # one whose stack is a Ruby thread's.
  def test_a_deep_document_is_freed_on_another_thread
    freed = in_child(<<~RUBY)
      require "weakref"
      native = nil
      Thread.new { native = WeakRef.new(Ferro::Kdl::KdlDocument.parse(("a {" * #{DEPTH}) + ("}" * #{DEPTH})).__send__(:native)) }.join
      Thread.new { GC.start; !native.weakref_alive? }.value
    RUBY

    assert freed
  end
end
