# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl's `v1` feature, which reads KDL version 1.0.0 through kdl 4.7.1
# (doc/contributors/design/gems/kdl.md, "Cargo features" and "KDL 1").
# A default build has no parse_v1, which TestFeatures checks, so these
# tests run in a build with the feature.
return unless Ferro::Kdl::FEATURES.include?("v1")

class TestV1 < Minitest::Test
  include KdlSuite

  Entry = Ferro::Kdl::KdlEntry
  Node = Ferro::Kdl::KdlNode
  Identifier = Ferro::Kdl::KdlIdentifier
  Value = Ferro::Kdl::KdlValue

  # In KDL 1, `true`, `false`, and `null` are values and a string is
  # quoted or a bare identifier; KDL 2 writes keywords with a `#`.
  V1_DOCUMENT = %(// a comment\nnode "arg" r#"raw"# 1_000 true null key=false {\n    child 0x10;\n}\n)

  def test_a_document_reads_kdl_1_and_prints_it_back_as_written
    document = KdlDocument.parse_v1(V1_DOCUMENT)

    assert_equal V1_DOCUMENT, document.to_s
    node = document.get("node")

    arguments = [
      Value::String.new("arg"),
      Value::String.new("raw"),
      Value::Integer.new(1000),
      Value::Bool.new(true),
      Value::Null,
    ]

    assert_equal arguments, node.entries.reject(&:name).map(&:value)
    assert_equal Value::Bool.new(false), node["key"]
    assert_equal Value::Integer.new(16), node.children.get("child")[0]
  end

  def test_kdl_2_does_not_read_kdl_1_s_keywords_and_kdl_1_does_not_read_kdl_2_s
    assert_raises(Kdl::KdlError) { KdlDocument.parse_v2("node true") }
    assert_equal Value::Bool.new(true), KdlDocument.parse_v1("node true").get("node")[0]
    assert_raises(Kdl::KdlError) { KdlDocument.parse_v1("node #true") }
  end

  def test_a_node_an_entry_and_an_identifier_read_kdl_1
    node = Node.parse_v1("node true key=null { child; }")

    assert_equal "node", node.name.value
    assert_equal Value::Bool.new(true), node[0]
    assert_equal Value::Null, node["key"]
    assert_equal "child", node.children.nodes.first.name.value
    assert_equal Value::Bool.new(true), Entry.parse_v1("true").value
    assert_equal Value::Null, Entry.parse_v1("key=null").value
    assert_equal "key", Entry.parse_v1("key=null").name.value
    assert_equal "foo", Identifier.parse_v1("foo").value
    assert_equal "foo bar", Identifier.parse_v1(%("foo bar")).value
  end

  def test_each_parser_raises_the_error_kdl_returns_with_its_span
    [[KdlDocument, "node 1."], [Node, "node 1."], [Entry, "1."], [Identifier, "1."]].each do |type, text|
      error = assert_raises(Kdl::KdlError, type.name) { type.parse_v1(text) }

      assert_equal text, error.input
      refute_empty error.diagnostics
      assert_kind_of Range, error.diagnostics.first.span
    end
  end

  def test_each_parser_answers_an_instance_of_its_receiver
    {
      Class.new(KdlDocument) => "a 1",
      Class.new(Node) => "a 1",
      Class.new(Entry) => "1",
      Class.new(Identifier) => "a",
    }.each do |subclass, text|
      parsed = subclass.parse_v1(text)

      assert_instance_of subclass, parsed
      refute_predicate parsed, :frozen? unless subclass < Identifier
    end
  end

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the v1_to_v2_format test of kdl 6.7.1
  #   src/entry.rs:642-696, ported
  #++

  # With `v1`, an entry's autoformat rewrites a kept format in KDL 2's
  # syntax (src/entry.rs:184-185).
  def test_a_v1_entry_autoformats_to_v2_syntax
    {
      %(r#"hello, world!"#) => %( #"hello, world!"#),
      %("hello, \\" world!") => %( "hello, \\" world!"),
      %("foo!`~.,<>") => " foo!`~.,<>",
      %("\nhello, world!") => %( """\n\nhello, world!\n"""),
      %(r#"\nhello, world!"#) => %( #"""\n\nhello, world!\n"""#),
      "true" => " #true",
      "false" => " #false",
      "null" => " #null",
      "1_234_567" => " 1_234_567",
      "1_234_567E-10" => " 1_234_567E-10",
    }.each do |v1, v2|
      entry = Entry.parse_v1(v1)
      entry.keep_format
      entry.autoformat

      assert_equal v2, entry.to_s, v1
    end
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_the_parse_releases_the_gvl
    big = "node 1 2 3 key=\"value\"\n" * 20_000
    worker = Thread.new { KdlDocument.parse_v1(big) }
    wakes = 0
    while worker.alive?
      sleep 0.001
      wakes += 1
    end

    assert_operator wakes, :>, 20
    assert_equal big, worker.value.to_s
  end

  # kdl 4.7.1's parser recurses about 424 levels to a MiB of stack, so a
  # Ruby thread's 1 MiB cannot read this; the gem's large stack can, and
  # the conversion to kdl 6.7.1's tree clones each level's subtree, so the
  # memory grows with the square of the depth
  # (doc/contributors/design/gems/kdl.md, "KDL 1").
  def test_a_document_nested_deeper_than_a_ruby_thread_s_stack_parses_on_another_thread
    depth = 700
    script = <<~RUBY
      text = ("a {\\n" * #{depth}) + ("}\\n" * #{depth})
      document = Ferro::Kdl::KdlDocument.parse_v1(text)
      node = Ferro::Kdl::KdlNode.parse_v1(text)
      [document.to_s == text, node.to_s == text]
    RUBY

    assert_equal [true, true], in_child("Thread.new { #{script} }.value")
  end
end
