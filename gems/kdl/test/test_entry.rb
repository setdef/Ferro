# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlEntry: an entry parsed alone or read from a node, its readers, and what
# its derives give it (docs/contributors/design/gems/kdl.md, "Readers").
class TestEntry < Minitest::Test
  include KdlSuite

  Entry = Ferro::Kdl::KdlEntry
  EntryFormat = Ferro::Kdl::KdlEntryFormat
  Identifier = Ferro::Kdl::KdlIdentifier
  Value = Ferro::Kdl::KdlValue

  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: Apache-2.0
  # SPDX-SnippetCopyrightText: 2020 Kat Marchán
  # SPDX-SnippetComment: the parsing test of kdl 6.7.1 src/entry.rs:547-631,
  #   ported to the readers, since Ruby has no struct literal for an entry
  #++

  def test_parsing
    entry = Entry.from_str("foo")

    assert_nil entry.ty
    assert_equal Value.from("foo"), entry.value
    assert_nil entry.name
    assert_equal EntryFormat.default.with(value_repr: "foo"), entry.format
    assert_equal 0...3, entry.span

    entry = Entry.from_str("foo=bar")

    assert_nil entry.ty
    assert_equal Value.from("bar"), entry.value
    assert_equal Identifier.from_str("foo"), entry.name
    assert_equal EntryFormat.default.with(value_repr: "bar"), entry.format
    assert_equal 0...7, entry.span

    entry = Entry.from_str(%( \\\n ("m\\"eh")0xDEADbeef\t\\\n))

    assert_equal Identifier.from_str(%("m\\"eh")), entry.ty
    assert_equal 5...12, entry.ty.span
    assert_equal Value::Integer.new(0xdeadbeef), entry.value
    assert_nil entry.name
    assert_equal EntryFormat.default.with(leading: " \\\n ", trailing: "\t\\\n", value_repr: "0xDEADbeef"), entry.format
    assert_equal 0...26, entry.span

    entry = Entry.from_str(%( \\\n "foo"=("m\\"eh")0xDEADbeef\t\\\n))

    assert_equal EntryFormat.new(leading: " \\\n ", trailing: "\t\\\n", value_repr: "0xDEADbeef", before_ty_name: "",
      after_ty_name: "", after_ty: "", after_key: "", after_eq: "", autoformat_keep: false), entry.format
    assert_equal Identifier.from_str(%("m\\"eh")), entry.ty
    assert_equal Value::Integer.new(0xdeadbeef), entry.value
    assert_equal Identifier.from_str(%("foo")), entry.name
  end

  #--
  # SPDX-SnippetEnd
  #++

  def test_parse_and_from_str_read_an_entry_alike
    assert_equal Entry.parse(" key=(t)1 "), Entry.from_str(" key=(t)1 ")
    assert_equal " key=(t)1 ", Entry.parse(" key=(t)1 ").to_s
    error = assert_raises(Kdl::KdlError) { Entry.parse("1.") }

    assert_equal "1.", error.input
    assert_raises(Kdl::KdlError) { Entry.from_str("1.") }
  end

  # An entry's len is the length of its text in bytes, as the crate's counts
  # it (src/entry.rs:154-162).
  def test_len_counts_the_bytes_of_the_text
    entry = Entry.parse(%( "é"))

    assert_equal 5, entry.len
    assert_equal entry.to_s.bytesize, entry.len
    refute entry.is_empty
  end

  def test_what_the_readers_answer_is_frozen
    entry = Entry.parse(%(key=(t)"text"))

    refute_predicate entry, :frozen?
    [entry.name, entry.ty, entry.value, entry.value.as_string, entry.format, entry.format.value_repr].each do |snapshot|
      assert_predicate snapshot, :frozen?
    end
    assert_raises(FrozenError) { entry.name.set_value("z") }
  end

  def test_parse_on_a_subclass_answers_the_subclass
    subclass = Class.new(Entry)

    assert_instance_of subclass, subclass.parse("1")
    assert_instance_of subclass, subclass.from_str("1")
  end

  # The crate's PartialEq and Hash leave the span out (src/entry.rs:21-39).
  def test_entries_compare_and_hash_without_their_spans
    first = Kdl::KdlNode.parse("a 1 1").entries[0]
    second = Kdl::KdlNode.parse("a 1 1").entries[1]

    refute_equal first.span, second.span
    assert_equal first, second
    assert first.eql?(second)
    assert_equal first.hash, second.hash
    refute_equal first, Kdl::KdlNode.parse("a 2").entries[0]
    refute_equal first, first.to_s
  end

  def test_debug_is_the_crates_text
    debug = Entry.parse("1").debug

    assert debug.start_with?("KdlEntry { ty: None, value: Integer(1), name: None, format: Some(KdlEntryFormat {"), debug
  end

  def test_the_format_debugs_and_defaults_as_the_crate_derives
    assert_equal EntryFormat.new("", "", "", "", "", "", "", "", false), EntryFormat.default
    assert_equal 'KdlEntryFormat { value_repr: "1", leading: "", trailing: "", after_ty: "", before_ty_name: "", ' \
      'after_ty_name: "", after_key: "", after_eq: "", autoformat_keep: true }',
      EntryFormat.default.with(value_repr: "1", autoformat_keep: true).debug
    assert_raises(TypeError) { EntryFormat.default.with(autoformat_keep: 1).debug }
    assert_raises(TypeError) { EntryFormat.default.with(leading: 1).debug }
    assert_raises(TypeError) { Kdl::KdlNodeFormat.default.with(leading: nil).debug }
    assert_raises(TypeError) { Kdl::KdlDocumentFormat.default.with(trailing: :x).debug }
  end

  def test_the_reference_examples
    node = Kdl::KdlNode.parse(%(server port=8080 (ip)"10.0.0.1"))

    assert_equal 8080, node.entry("port").value.as_integer
    assert_equal "ip", node.entry(0).ty.value
    assert_equal "key=1.50", Entry.parse("key=1.50").to_s
    assert Entry.from_str("#true").value.as_bool
    assert_equal 16, Entry.parse("key=0x10").value.as_integer
    assert_equal "u8", Entry.parse("(u8)1").ty.value
    assert_equal "key=(t)2", "node 1 key=(t)2".byteslice(Kdl::KdlNode.parse("node 1 key=(t)2").entry("key").span)
    assert_equal "1.0e2", Entry.parse(" 1.0e2").format.value_repr
    assert_equal [" 1", "  key=0x2"], Kdl::KdlNode.parse("node 1  key=0x2").entries.map(&:to_s)
    refute_equal Entry.parse("16"), Entry.parse("0x10")
    assert_equal "0xff", Entry.parse("0xff").format.value_repr
  end
end
