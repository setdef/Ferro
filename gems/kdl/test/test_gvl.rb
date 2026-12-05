# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl parses and prints a document with Ruby's global VM lock released, so
# another Ruby thread runs meanwhile (gems/kdl/docs/contributors/design.md,
# "The GVL"). Each test makes a call on a worker thread that the native
# layer holds where it runs without the lock, until this thread has run
# and lets it go (KdlSuite#releases_during): a call that held the lock
# could never let it go, and the test counts no wake and reads no clock,
# so a machine however slow or loaded passes it.
class TestGvl < Minitest::Test
  include KdlSuite

  # A document of a few thousand nodes: the calls hold nothing back for its
  # size, since the test decides when each call ends.
  DOCUMENT = ("node 1 2 3 key=\"value\"\n" * 1_000).freeze

  # A document of 60,000 nodes, for the one test that reads an error from
  # far into a long parse.
  BIG = ("node 1 2 3 key=\"value\"\n" * 60_000).freeze

  # Asserts that +call+ ran with the lock released, and answers its value.
  private def assert_released(message = nil, &call)
    released, value = releases_during(&call)

    assert_predicate released, :positive?, message || "the call kept the global VM lock"
    value
  end

  def test_another_thread_runs_while_a_document_parses
    document = assert_released { KdlDocument.parse(DOCUMENT) }

    assert_equal DOCUMENT, document.to_s
  end

  def test_the_other_entry_points_release_the_lock_too
    %i[parse_v2 from_str].each do |parser|
      assert_released(parser) { KdlDocument.public_send(parser, DOCUMENT) }
    end
  end

  def test_another_thread_runs_while_a_document_deserializes
    data = assert_released { Kdl::De.from_str(DOCUMENT) }

    assert_equal 1_000, data["node"].size
  end

  # Se walks the value with the lock held, and serializes and prints it
  # without.
  def test_another_thread_runs_while_a_value_serializes
    value = Array.new(1_000) { |index| ["value #{index}", 1, 2, 3] }
    text = assert_released { Kdl::Se.to_string(value) }

    assert_equal 1_000, text.lines.size
  end

  def test_another_thread_runs_while_a_value_serializes_to_a_document
    value = Array.new(1_000) { |index| ["value #{index}", 1, 2, 3] }
    document = assert_released { Kdl::Se.to_document(value) }

    assert_equal 1_000, document.nodes.size
  end

  Item = Data.define(:value)

  # A type reads and writes with the lock released as Ruby's data does.
  def test_another_thread_runs_while_a_value_of_a_type_reads_and_writes
    type = [:map, :string, [:seq, :any]]
    data = assert_released { Kdl::De.from_str(type, DOCUMENT) }

    assert_equal 1_000, data["node"].size
    items = [:seq, [:struct, Item, { value: :u16 }]]
    text = assert_released { Kdl::Se.to_string(items, Array.new(1_000) { |index| Item.new(value: index) }) }

    assert_equal 1_000, text.scan("value").size
    document = assert_released { Kdl::Se.to_document(items, [Item.new(value: 1)]) }

    assert_equal 1, document.nodes.size
  end

  def test_another_thread_runs_while_a_document_prints
    document = KdlDocument.parse(DOCUMENT)
    text = assert_released { document.to_s }

    assert_equal DOCUMENT, text
  end

  # A node with as many entries as DOCUMENT has nodes, for the node's calls.
  NODE = "node #{'1 2 3 key="value" ' * 1_000}".freeze

  # A string value, for the entry's and the identifier's, which hold one
  # value each.
  LONG = ("a" * 1_000).freeze

  def test_another_thread_runs_while_a_node_parses
    %i[parse from_str].each do |parser|
      node = assert_released(parser) { Kdl::KdlNode.public_send(parser, NODE) }

      assert_equal 4_000, node.len, parser
    end
  end

  def test_another_thread_runs_while_an_entry_parses
    %i[parse from_str].each do |parser|
      entry = assert_released(parser) { Kdl::KdlEntry.public_send(parser, %(key="#{LONG}")) }

      assert_equal LONG.bytesize, entry.value.deconstruct.first.bytesize, parser
    end
  end

  def test_another_thread_runs_while_an_identifier_parses
    %i[parse from_str].each do |parser|
      identifier = assert_released(parser) { Kdl::KdlIdentifier.public_send(parser, %("#{LONG}")) }

      assert_equal LONG.bytesize, identifier.value.bytesize, parser
    end
  end

  def test_another_thread_runs_while_a_node_prints
    node = Kdl::KdlNode.parse(NODE)
    text = assert_released { node.to_s }

    assert_equal NODE, text
  end

  # len and is_empty print the document to count its bytes.
  def test_another_thread_runs_while_a_document_counts_its_bytes
    document = KdlDocument.parse(DOCUMENT)
    {
      len: DOCUMENT.bytesize,
      is_empty: false,
    }.each do |reader, expected|
      assert_equal expected, assert_released(reader) { document.public_send(reader) }, reader
    end
  end

  # debug keeps the lock, so the helper sees no release, and does not wait
  # for one.
  def test_a_call_that_keeps_the_lock_releases_none
    document = KdlDocument.parse("node")
    released, debug = releases_during { document.debug }

    assert_equal 0, released
    assert_includes debug, "KdlDocument"
  end

  def test_an_error_from_a_long_parse_arrives_whole
    error = assert_raises(Kdl::KdlError) { KdlDocument.parse("#{BIG}node 1.") }

    assert_equal BIG.bytesize + "node ".bytesize, error.diagnostics.first.span.begin
  end
end
