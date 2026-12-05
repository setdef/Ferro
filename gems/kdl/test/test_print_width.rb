# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# kdl 6.7.1 prints a node that has no format data after four columns for
# each level it nests, and Rust's format width is 16 bits, so it panics for
# a node 16,385 levels down (gems/kdl/docs/contributors/design.md,
# "Printing too deeply"). The gem refuses that print first, with the panic's text and
# RangeError. Each test runs in a child Ruby, on a Ruby thread, since the
# trees are deep.
class TestPrintWidth < Minitest::Test
  include KdlSuite

  # The text of the panic, which Rust's core::fmt writes.
  OUT_OF_RANGE = "Formatting argument out of range"

  # One more level than kdl can indent: 4 * 16,383 columns fit in 16 bits,
  # and 4 * 16,384 do not.
  LEVELS = 16_385

  # Prints through every call that does, and answers what each raised, or
  # "printed".
  PRINTS = <<~RUBY
    def attempt
      yield
      "printed"
    rescue => error
      [error.class.name, error.message]
    end
    def prints(document, node)
      [attempt { document.to_s }, attempt { document.len }, attempt { document.is_empty },
        attempt { node.to_s }]
    end
  RUBY

  REFUSED = [["RangeError", OUT_OF_RANGE]] * 4

  def test_a_document_without_format_is_refused_when_it_nests_too_deeply
    prints = in_child(<<~RUBY)
      Thread.new do
        #{PRINTS}
        levels = #{LEVELS}
        document = Ferro::Kdl::KdlDocument.parse(("a {" * levels) + ("}" * levels))
        document.clear_format_recursive
        prints(document, document.nodes.first)
      end.value
    RUBY

    assert_equal REFUSED, prints
  end

  # A tree made through the API has no format data, and autoformat gives a
  # node format data only where it had some.
  def test_a_tree_built_through_the_api_is_refused_when_it_nests_too_deeply
    prints = in_child(<<~RUBY)
      Thread.new do
        #{PRINTS}
        levels = #{LEVELS - 1}
        below = Ferro::Kdl::KdlDocument.parse(("a {" * levels) + ("}" * levels))
        below.clear_format_recursive
        node = Ferro::Kdl::KdlNode.new("a")
        node.set_children(below)
        document = Ferro::Kdl::KdlDocument.new
        document.nodes_mut { |nodes| nodes << node }
        before = prints(document, node)
        document.autoformat
        [before, prints(document, document.nodes.first)]
      end.value
    RUBY

    assert_equal [REFUSED, REFUSED], prints
  end

  # autoformat keeps a parsed node's format data, so a parsed document does
  # not nest too deeply for it.
  def test_a_parsed_document_autoformatted_has_format_and_prints
    printed = in_child(<<~RUBY)
      Thread.new do
        levels = #{LEVELS}
        document = Ferro::Kdl::KdlDocument.parse(("a {" * levels) + ("}" * levels))
        document.autoformat
        document.to_s.count("a")
      end.value
    RUBY

    assert_equal LEVELS, printed
  end

  def test_a_parsed_document_keeps_its_format_and_prints_at_any_depth
    printed = in_child(<<~RUBY)
      Thread.new do
        levels = #{LEVELS}
        text = ("a {" * levels) + ("}" * levels)
        document = Ferro::Kdl::KdlDocument.parse(text)
        [document.to_s == text, document.nodes.first.to_s == text, document.len == text.bytesize,
          document.is_empty]
      end.value
    RUBY

    assert_equal [true, true, true, false], printed
  end
end
