# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl parses and prints a document with Ruby's global VM lock released, so
# another Ruby thread runs meanwhile (docs/contributors/design/gems/kdl.md,
# "The GVL"). The main thread sleeps for a millisecond at a time while a
# worker thread makes the call: it wakes only when it can take the lock, so
# a call that held the lock would leave it with a wake or two, those the
# lock's hand-over at the call's end lets it have.
class TestGvl < Minitest::Test
  include KdlSuite

  # A document that takes long to parse and to print: flat, so no stack of
  # kdl's is deep.
  BIG = ("node 1 2 3 key=\"value\"\n" * 60_000).freeze

  # How many times the main thread woke while +block+ ran on a worker.
  WAKES = 20

  private def wakes_during(&)
    worker = Thread.new(&)
    wakes = 0
    while worker.alive?
      sleep 0.001
      wakes += 1
    end
    [wakes, worker.value]
  end

  def test_another_thread_runs_while_a_document_parses
    wakes, document = wakes_during { KdlDocument.parse(BIG) }

    assert_operator wakes, :>, WAKES
    assert_equal BIG.bytesize, document.to_s.bytesize
  end

  def test_the_other_entry_points_release_the_lock_too
    %i[parse_v2 from_str].each do |parser|
      wakes, = wakes_during { KdlDocument.public_send(parser, BIG) }

      assert_operator wakes, :>, WAKES, parser
    end
  end

  def test_another_thread_runs_while_a_document_deserializes
    wakes, data = wakes_during { Kdl::De.from_str(BIG) }

    assert_operator wakes, :>, WAKES
    assert_equal 60_000, data["node"].size
  end

  # Se walks the value with the lock held, and serializes and prints it
  # without, which takes most of the call.
  def test_another_thread_runs_while_a_value_serializes
    value = Array.new(60_000) { |index| ["value #{index}", 1, 2, 3] }
    wakes, text = wakes_during { Array.new(5) { Kdl::Se.to_string(value) }.last }

    assert_operator wakes, :>, WAKES
    assert_equal 60_000, text.lines.size
  end

  def test_another_thread_runs_while_a_document_prints
    document = KdlDocument.parse(BIG)
    wakes, = wakes_during { 30.times { document.to_s } }

    assert_operator wakes, :>, WAKES
  end

  # A node with as many entries as BIG has, for the node's calls.
  BIG_NODE = "node #{'1 2 3 key="value" ' * 60_000}".freeze

  # A string value long enough that reading it takes as long, for the
  # entry's and the identifier's, which hold one value each.
  LONG = ("a" * 1_000_000).freeze

  def test_another_thread_runs_while_a_node_parses
    %i[parse from_str].each do |parser|
      wakes, node = wakes_during { Kdl::KdlNode.public_send(parser, BIG_NODE) }

      assert_operator wakes, :>, WAKES, parser
      assert_equal 240_000, node.len
    end
  end

  def test_another_thread_runs_while_an_entry_parses
    %i[parse from_str].each do |parser|
      wakes, entry = wakes_during { Kdl::KdlEntry.public_send(parser, %(key="#{LONG}")) }

      assert_operator wakes, :>, WAKES, parser
      assert_equal LONG.bytesize, entry.value.deconstruct.first.bytesize
    end
  end

  def test_another_thread_runs_while_an_identifier_parses
    %i[parse from_str].each do |parser|
      wakes, identifier = wakes_during { Kdl::KdlIdentifier.public_send(parser, %("#{LONG}")) }

      assert_operator wakes, :>, WAKES, parser
      assert_equal LONG.bytesize, identifier.value.bytesize
    end
  end

  def test_another_thread_runs_while_a_node_prints
    node = Kdl::KdlNode.parse(BIG_NODE)
    wakes, = wakes_during { 30.times { node.to_s } }

    assert_operator wakes, :>, WAKES
  end

  # len and is_empty print the document to count its bytes.
  def test_another_thread_runs_while_a_document_counts_its_bytes
    document = KdlDocument.parse(BIG)
    {
      len: -> { 30.times { document.len } },
      is_empty: -> { 30.times { document.is_empty } },
    }.each do |reader, call|
      wakes, = wakes_during(&call)

      assert_operator wakes, :>, WAKES, reader
    end
  end

  def test_another_thread_runs_while_a_value_serializes_to_a_document
    value = Array.new(60_000) { |index| ["value #{index}", 1, 2, 3] }
    wakes, document = wakes_during { Array.new(5) { Kdl::Se.to_document(value) }.last }

    assert_operator wakes, :>, WAKES
    assert_equal 60_000, document.nodes.size
  end

  def test_an_error_from_a_long_parse_arrives_whole
    error = assert_raises(Kdl::KdlError) { KdlDocument.parse("#{BIG}node 1.") }

    assert_equal BIG.bytesize + "node ".bytesize, error.diagnostics.first.span.begin
  end
end
