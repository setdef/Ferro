# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl's `v1-fallback` feature, which makes `parse` try KDL version 2 and
# then KDL version 1 (gems/kdl/docs/contributors/design.md, "Cargo
# features"). TestFeatures checks both sides of what it changes, so these
# tests run in a build with the feature, and look at the errors and the
# edges.
return unless Ferro::Kdl::FEATURES.include?("v1-fallback")

class TestV1Fallback < Minitest::Test
  include KdlSuite

  Entry = Ferro::Kdl::KdlEntry
  Node = Ferro::Kdl::KdlNode
  Identifier = Ferro::Kdl::KdlIdentifier
  Value = Ferro::Kdl::KdlValue

  def error_of(type, reader, text)
    assert_raises(Kdl::KdlError, "#{type.name}.#{reader} #{text.inspect}") { type.public_send(reader, text) }
  end

  def test_a_document_in_kdl_1_is_read_as_kdl_1_through_parse_and_from_str
    %i[parse from_str].each do |reader|
      document = KdlDocument.public_send(reader, "node true null key=false\n")

      assert_equal "node true null key=false\n", document.to_s
      assert_equal [Value::Bool.new(true), Value::Null], document.get("node").entries.reject(&:name).map(&:value)
      assert_equal Value::Bool.new(false), document.get("node")["key"]
    end
  end

  def test_a_document_in_kdl_2_is_read_as_kdl_2
    document = KdlDocument.parse("node #true\n")

    assert_equal Value::Bool.new(true), document.get("node")[0]
    assert_equal document, KdlDocument.parse_v2("node #true\n")
    assert_raises(Kdl::KdlError) { KdlDocument.parse_v1("node #true\n") }
  end

  # kdl 6.7.1 keeps the error of the version `detect_v1` says the text was
  # meant for (src/document.rs:355-364, :507-519): KDL 1's where the text
  # has ` true`, ` false`, ` null`, `r#"`, a space and a quote that end a
  # line, or a first line that says `kdl-version 1`, and KDL 2's otherwise.
  def test_a_document_that_is_neither_raises_the_error_of_the_version_it_looks_like
    {
      "node true 1." => [:parse_v1, :parse_v2],
      "node false 1." => [:parse_v1, :parse_v2],
      "node null 1." => [:parse_v1, :parse_v2],
      %(node r#"raw"# 1.) => [:parse_v1, :parse_v2],
      %(node "\n) => [:parse_v1, :parse_v2],
      "// kdl-version 1\nnode 1." => [:parse_v1, :parse_v2],
      "node 1." => [:parse_v2, :parse_v1],
      "node #true 1." => [:parse_v2, :parse_v1],
    }.each do |text, (kept, other)|
      %i[parse from_str].each do |reader|
        error = error_of(KdlDocument, reader, text)

        assert_equal error_of(KdlDocument, kept, text), error, "#{reader} #{text.inspect}"
        refute_equal error_of(KdlDocument, other, text), error, "#{reader} #{text.inspect}"
      end
    end
  end

  # A node, an entry, and an identifier keep KDL 2's errors where neither
  # version reads the text, whatever it looks like (src/node.rs:345-346,
  # src/entry.rs:211-212, src/identifier.rs:104-105).
  def test_a_node_an_entry_and_an_identifier_that_are_neither_raise_the_error_of_kdl_2
    [[Node, "node true 1."], [Node, "node 1."], [Entry, "key=true=1"], [Entry, "1."], [Identifier, "1."]].each do |type, text|
      %i[parse from_str].each do |reader|
        error = error_of(type, reader, text)

        refute_equal error_of(type, :parse_v1, text), error, "#{type}.#{reader} #{text.inspect}"
        assert_equal text, error.input
        refute_empty error.diagnostics
      end
    end
    assert_equal error_of(Node, :from_str, "node true 1."), error_of(Node, :parse, "node true 1.")
  end

  # De.from_str parses with the crate's `FromStr` (src/de.rs:395-399), so
  # it reads KDL 1 as `parse` does, and fails with the error of the version
  # `parse` would raise.
  def test_de_from_str_reads_kdl_1_as_parse_does
    assert_equal({ "node" => { "key" => false } }, Kdl::De.from_str("node true key=false\n"))
    assert_equal({ "node" => true }, Kdl::De.from_str("node #true\n"))
  end

  def test_de_from_str_raises_the_error_of_the_version_parse_would_raise
    ["node true 1.", "node 1."].each do |text|
      error = assert_raises(Kdl::De::Error, text) { Kdl::De.from_str(text) }

      assert_equal error_of(KdlDocument, :parse, text).diagnostics.first, error.diagnostic, text
    end
  end

  def test_a_node_reads_kdl_1_through_parse_and_not_through_from_str
    assert_equal Node.parse_v1("node true"), Node.parse("node true")
    assert_equal Value::Bool.new(true), Node.parse("node true")[0]
    error_of(Node, :from_str, "node true")
  end

  def test_an_entry_and_an_identifier_read_kdl_1_through_parse_and_from_str
    %i[parse from_str].each do |reader|
      assert_equal Value::Null, Entry.public_send(reader, "key=null").value
      assert_equal "foo#bar", Identifier.public_send(reader, "foo#bar").value
    end
  end

  def test_each_reader_answers_an_instance_of_its_receiver
    {
      Class.new(KdlDocument) => ["a true", %i[parse from_str]],
      Class.new(Node) => ["a true", %i[parse]],
      Class.new(Entry) => ["key=true", %i[parse from_str]],
      Class.new(Identifier) => ["foo#bar", %i[parse from_str]],
    }.each do |subclass, (text, readers)|
      readers.each { |reader| assert_instance_of subclass, subclass.public_send(reader, text), "#{reader} #{text}" }
    end
  end

  # kdl 4.7.1's parser needs more stack a level than a Ruby thread has, so
  # the fallback reads a document KDL 2 refuses on the gem's large stack, as
  # parse_v1 does (gems/kdl/docs/contributors/design.md, "KDL 1").
  def test_a_kdl_1_document_nested_deeper_than_a_ruby_thread_s_stack_parses_through_parse
    depth = 700
    script = <<~RUBY
      text = ("a true {\\n" * #{depth}) + ("}\\n" * #{depth})
      [Ferro::Kdl::KdlDocument.parse(text).to_s == text, Ferro::Kdl::KdlNode.parse(text).to_s == text]
    RUBY

    assert_equal [true, true], in_child("Thread.new { #{script} }.value")
  end

  def test_the_fallback_releases_the_gvl
    big = "node true 2 3 key=\"value\"\n" * 20_000
    worker = Thread.new { KdlDocument.parse(big) }
    wakes = 0
    while worker.alive?
      sleep 0.001
      wakes += 1
    end

    assert_operator wakes, :>, 20
    assert_equal big, worker.value.to_s
  end
end
