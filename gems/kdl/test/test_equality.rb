# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# What KdlDocument takes from kdl's derives: Clone for dup and clone,
# PartialEq, Eq, and Hash for ==, eql?, and hash, and Debug for debug
# (docs/contributors/design/translation.md, "Equality and copies").
class TestEquality < Minitest::Test
  include KdlSuite

  TEXT = "// a\nnode 1 key=\"v\" {\n    child\n}\n"

  def test_documents_parsed_from_the_same_text_are_equal_and_hash_alike
    one = KdlDocument.parse(TEXT)
    other = KdlDocument.parse(TEXT)

    assert_equal one, other
    assert one.eql?(other)
    assert_equal one.hash, other.hash
    refute_same one, other
  end

  def test_documents_that_print_differently_are_not_equal
    one = KdlDocument.parse(TEXT)

    refute_equal one, KdlDocument.parse("node 1 key=\"v\" {\n    child\n}\n")
    refute_equal one, KdlDocument.parse(TEXT.sub("child", "kid"))
    refute_equal one, KdlDocument.parse(TEXT.sub("node 1", "node 2"))
    refute_equal one.hash, KdlDocument.parse(TEXT.sub("child", "kid")).hash
  end

  def test_a_document_equals_no_other_class
    document = KdlDocument.parse("a\n")

    refute_equal document, "a\n"
    refute_equal document, nil
    refute document.eql?("a\n")
  end

  def test_a_documents_hash_is_an_integer_a_hash_and_a_set_can_use
    document = KdlDocument.parse(TEXT)
    table = { document => :found }

    assert_kind_of Integer, document.hash
    assert_equal :found, table[KdlDocument.parse(TEXT)]
    assert_equal 1, [document, KdlDocument.parse(TEXT)].uniq.size
  end

  def test_dup_and_clone_make_another_equal_document
    document = KdlDocument.parse(TEXT)

    [document.dup, document.clone].each do |copy|
      assert_instance_of KdlDocument, copy
      assert_equal document, copy
      refute_same document, copy
      assert_equal TEXT, copy.to_s
      refute_predicate copy, :frozen?
    end
  end

  def test_a_frozen_document_clones_frozen_and_dups_unfrozen
    document = KdlDocument.parse(TEXT).freeze

    assert_predicate document.clone, :frozen?
    refute_predicate document.dup, :frozen?
    assert_equal TEXT, document.dup.to_s
  end

  def test_freezing_a_document_leaves_it_readable
    document = KdlDocument.parse(TEXT).freeze

    assert_equal TEXT, document.to_s
    assert_equal document, KdlDocument.parse(TEXT)
  end
end
