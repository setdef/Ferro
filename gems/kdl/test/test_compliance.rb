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
# SPDX-SnippetComment: ported from kdl 6.7.1 tests/compliance.rs:44-230
#   and its test cases, tests/test_cases (read from the crate's own source)
#++

# kdl's compliance test as the crate runs it: each document with an
# expected file is autoformatted without comments, its strings written
# again, its names' formatting cleared, its repeated properties dropped but
# the last, and its empty children removed, through the crate's &mut
# accessors, and then printed and compared with the expected text. Every
# step goes through the gem's blocks, so the suite checks that what they
# store is what Rust's references would have changed.
class TestCompliance < Minitest::Test
  include KdlSuite

  KdlValue = Ferro::Kdl::KdlValue

  INPUT = File.join(KdlSuite.crate_dir, "tests", "test_cases", "input").freeze
  EXPECTED = File.join(KdlSuite.crate_dir, "tests", "test_cases", "expected_kdl").freeze

  private def read(directory, name)
    File.read(File.join(directory, name), encoding: "UTF-8").gsub("\r\n", "\n")
  end

  # Runs `edit` on each node of `document` and, recursively, of their
  # children, as the crate's helpers recurse through children_mut.
  private def each_node(document, &edit)
    document.nodes_mut do |nodes|
      nodes.each do |node|
        edit.call(node)
        node.ensure_children { |children| each_node(children, &edit) } if node.children
      end
    end
  end

  private def normalize_strings(document)
    each_node(document) do |node|
      node.entries_mut do |entries|
        entries.each do |entry|
          text = entry.value.as_string
          entry.value_mut { KdlValue::String.new(text) } if text
        end
      end
    end
  end

  private def normalize_identifiers(document)
    each_node(document) do |node|
      node.name_mut(&:clear_format)
      node.entries_mut { |entries| entries.each { |entry| entry.name_mut(&:clear_format) } }
    end
  end

  # The crate keys its map on the KdlIdentifier (tests/compliance.rs:155-185),
  # which compares its value and its repr. Keying on the name's value is the
  # same only because normalize_identifiers has already cleared every name's
  # format, so two names with one value have one repr (none).
  private def dedupe_props(document)
    each_node(document) do |node|
      node.entries_mut do |entries|
        last = entries.each_with_index.filter_map { |entry, index| [entry.name.value, index] if entry.name }.to_h
        entries.select!.with_index { |entry, index| entry.name.nil? || last[entry.name.value] == index }
      end
    end
  end

  private def remove_empty_children(document)
    document.nodes_mut do |nodes|
      nodes.each do |node|
        node.children_mut { |children| children&.nodes&.empty? ? nil : children }
        node.ensure_children { |children| remove_empty_children(children) } if node.children
      end
    end
  end

  private def stringify_to_expected(document)
    document.autoformat_no_comments
    normalize_strings(document)
    normalize_identifiers(document)
    dedupe_props(document)
    remove_empty_children(document)
    document.to_s
  end

  def test_every_document_with_an_expected_file_normalizes_to_it
    names = Dir.children(INPUT) & Dir.children(EXPECTED)
    wrong = names.sort.reject do |name|
      stringify_to_expected(KdlDocument.parse(read(INPUT, name))) == read(EXPECTED, name)
    end

    assert_operator names.size, :>=, 200
    assert_empty wrong
  end
end

#--
# SPDX-SnippetEnd
#++
