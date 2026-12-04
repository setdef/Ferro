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
# SPDX-SnippetComment: ported from kdl 6.7.1 tests/compliance.rs and its
#   test cases, tests/test_cases (read from the crate's own source)
#++

# kdl's compliance suite, ported. Each input under tests/test_cases/input
# that has a file of the same name under expected_kdl is a document, and
# kdl keeps its comments, spacing, and number formats, so it prints back
# byte for byte. The rest are not documents (their names end in +_fail+).
class TestParse < Minitest::Test
  include KdlSuite

  INPUT = File.join(KdlSuite.crate_dir, "tests", "test_cases", "input").freeze
  EXPECTED = File.join(KdlSuite.crate_dir, "tests", "test_cases", "expected_kdl").freeze

  # kdl's compliance test reads each file with its line endings normalized.
  private def source(name)
    File.read(File.join(INPUT, name), encoding: "UTF-8").gsub("\r\n", "\n")
  end

  private def names(directory)
    Dir.children(directory).sort
  end

  def test_the_compliance_suite_is_there_to_read
    assert_operator names(INPUT).size, :>=, 300
    assert_empty names(EXPECTED) - names(INPUT)
  end

  def test_every_compliance_input_with_an_expected_file_prints_back_byte_for_byte
    wrong = ((names(INPUT) & names(EXPECTED)) - PRINTED_DIFFERENTLY.keys).reject do |name|
      KdlDocument.parse(source(name)).to_s == source(name)
    rescue Kdl::KdlError
      false
    end

    assert_empty wrong
  end

  # kdl 6.7.1 drops what lies between a node's type annotation and its name,
  # and the space and line break between a node's closing brace and the next
  # node, so these five documents print back differently. kdl's own
  # compliance test does not see it, since it prints each document with
  # `autoformat_no_comments` before it compares.
  PRINTED_DIFFERENTLY = {
    "comment_after_node_type.kdl" => "(type)node\n",
    "comment_in_node_type.kdl" => "(type)node\n",
    "space_after_node.kdl" => "node1 {\n    child\n}node2 {\n    child\n}\n",
    "space_after_node_type.kdl" => "(type)node\n",
    "space_in_node_type.kdl" => "(type)node\n",
  }.freeze

  def test_the_documents_kdl_prints_back_differently_are_pinned_as_the_crate_prints_them
    assert_equal PRINTED_DIFFERENTLY, PRINTED_DIFFERENTLY.keys.to_h { |name| [name, KdlDocument.parse(source(name)).to_s] }
  end

  # kdl's compliance test only checks the inputs that have an expected file,
  # and its check that the others fail is commented out
  # (tests/compliance.rs:107-108). These three, of the 88 that have none, are
  # documents to kdl 6.7.1.
  PARSED_ANYWAY = %w[hex.kdl multiline_raw_string_single_line_err_fail.kdl unicode_delete_fail.kdl].freeze

  # A build with `v1-fallback` reads the ones that are KDL 1 through `parse`,
  # so it asks `parse_v2`, which kdl's test cases are for.
  KDL_2_READER = Kdl::FEATURES.include?("v1-fallback") ? :parse_v2 : :parse

  def test_every_compliance_input_without_an_expected_file_but_three_is_refused
    parsed = (names(INPUT) - names(EXPECTED)).select do |name|
      KdlDocument.public_send(KDL_2_READER, source(name))
    rescue Kdl::KdlError => error
      error.diagnostics.empty?
    end

    assert_equal PARSED_ANYWAY, parsed
  end

  def test_the_three_that_have_no_expected_file_and_parse_print_back_byte_for_byte
    PARSED_ANYWAY.each { |name| assert_equal source(name), KdlDocument.parse(source(name)).to_s, name }
  end

  def test_the_three_entry_points_read_a_document_alike
    text = "// a comment\nnode 1 \"two\" key=#true {\n    child\n}\n"

    [KdlDocument.parse(text), KdlDocument.parse_v2(text), KdlDocument.from_str(text)].each do |document|
      assert_instance_of KdlDocument, document
      assert_equal text, document.to_s
    end
    assert_equal KdlDocument.parse(text), KdlDocument.parse_v2(text)
    assert_equal KdlDocument.parse(text), KdlDocument.from_str(text)
  end

  def test_an_empty_text_is_an_empty_document
    assert_equal "", KdlDocument.parse("").to_s
    assert_equal "  \n", KdlDocument.parse("  \n").to_s
  end

  def test_printing_gives_a_new_unfrozen_utf_8_string_each_time
    document = KdlDocument.parse("名前 \"💯\"\n")
    first = document.to_s

    assert_equal Encoding::UTF_8, first.encoding
    refute_predicate first, :frozen?
    refute_same first, document.to_s
    assert_equal "名前 \"💯\"\n", first
  end

  def test_a_string_in_another_encoding_is_read_as_utf_8_text
    document = KdlDocument.parse("node \"é\"\n".encode(Encoding::UTF_16LE))

    assert_equal "node \"é\"\n", document.to_s
  end

  def test_text_that_is_not_utf_8_raises_encoding_error
    error = assert_raises(EncodingError) { KdlDocument.parse("node \xFF\n") }

    assert_equal "invalid byte sequence in UTF-8", error.message
    assert_raises(EncodingError) { KdlDocument.parse_v2("node \xFF\n".b) }
    assert_raises(EncodingError) { KdlDocument.from_str("node \xFF\n") }
  end

  def test_something_that_is_not_a_string_raises_type_error
    [nil, :node, 1, ["node"]].each do |value|
      %i[parse parse_v2 from_str].each do |parser|
        assert_raises(TypeError, "#{parser} #{value.inspect}") { KdlDocument.public_send(parser, value) }
      end
    end
  end

  def test_a_document_is_allocated_by_its_constructors_alone
    assert_raises(NoMethodError) { KdlDocument.allocate }
  end

  def test_the_error_is_not_the_gems_base_error
    error = assert_raises(Kdl::KdlError) { KdlDocument.parse("node 1.") }

    refute_kind_of Kdl::Error, error
  end

  def test_debug_is_the_crates_debug_text
    assert_equal "KdlDocument { nodes: [], format: Some(KdlDocumentFormat { leading: \"\", trailing: \"\" }), " \
      "span: SourceSpan { offset: SourceOffset(0), length: 0 } }", KdlDocument.parse("").debug
    assert_includes KdlDocument.parse("a 1").debug, "nodes: [KdlNode {"
    assert_match(/\A#<Ferro::Kdl::KdlDocument:0x\h+/, KdlDocument.parse("a 1").inspect)
  end
end

#--
# SPDX-SnippetEnd
#++
