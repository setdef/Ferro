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
# SPDX-SnippetComment: ported from kdl 6.7.1 src/v2_parser.rs:2095-2557
#   (mod failure_tests): each input, and the diagnostics kdl gives for it
#++

# kdl's failure tests, ported: the diagnostics the parser gives for text that
# is not a KDL document, each with its span, message, label, help, and
# severity. A span is a Range of byte offsets, which String#byteslice reads.
class TestFailures < Minitest::Test
  include KdlSuite

  # bad_node_name_test
  BAD_NODE_NAME_TEST = [
    [
      "foo { bar; { baz; }; }",
      [
        [11...12, "Found child block instead of node name", "not node name", "Did you forget to add the node name itself? Or perhaps terminated the node before its child block?", :Error],
      ],
    ],
    [
      "no/de 1 {\n    1 2 foo\n    bad#\n}",
      [
        [0...5, "Expected identifier string", "not identifier string", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
        [0...5, "Found invalid node name", "not node name", "This can be any string type, including a quoted, raw, or multiline string, as well as a plain identifier string.", :Error],
        [14...15, "Found invalid node name", "not node name", "This can be any string type, including a quoted, raw, or multiline string, as well as a plain identifier string.", :Error],
        [26...30, "Expected identifier string", "not identifier string", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
        [26...30, "Found invalid node name", "not node name", "This can be any string type, including a quoted, raw, or multiline string, as well as a plain identifier string.", :Error],
      ],
    ],
  ].freeze

  # bad_entry_number_test
  BAD_ENTRY_NUMBER_TEST = [
    [
      "node 1asdf 2",
      [
        [5...10, "Expected integer", "not integer", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
    [
      "node 0x1asdf 2",
      [
        [5...12, "Expected hexadecimal number", "not hexadecimal number", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
    [
      "node 0o1asdf 2",
      [
        [5...12, "Expected octal number", "not octal number", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
    [
      "node 0b1asdf 2",
      [
        [5...12, "Expected binary number", "not binary number", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
    [
      "node 1.0asdf 2",
      [
        [5...12, "Expected float", "not float", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
    [
      "node 1.asdf 2",
      [
        [5...11, "Non-digit character found after the '.' of a float", "not float", nil, :Error],
      ],
    ],
    [
      "node 1.0easdf 2",
      [
        [5...13, "Non-digit character found in the exponent part of a float", "not float", "Floats with exponent parts should look like '2.0e123', or '43.3E-4'.", :Error],
      ],
    ],
  ].freeze

  # bad_string_test
  BAD_STRING_TEST = [
    [
      "node \" 1",
      [
        [5...8, "Expected quoted string", "not quoted string", nil, :Error],
      ],
    ],
    [
      "node \"foo\"1",
      [
        [5...11, "Expected quoted string", "not quoted string", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
    [
      "node \"\nlet's do multiline!\"",
      [
        [5...6, "Unexpected newline in single-line quoted string", "not quoted string", "You can make a string multi-line by wrapping it in '\"\"\"', with a newline immediately after the opening quotes.", :Error],
        [16...27, "Expected identifier string", "not identifier string", "A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?", :Error],
      ],
    ],
  ].freeze

  # bad_child_test
  BAD_CHILD_TEST = [
    [
      "node {",
      [
        [5...6, "No closing '}' for child block", "not closed", nil, :Error],
      ],
    ],
    [
      "node {}}",
      [
        [7...8, "Expected end of document", "not EOF", nil, :Error],
      ],
    ],
    [
      "node }{",
      [
        [5...6, "Expected end of document", "not EOF", nil, :Error],
        [6...7, "Found child block instead of node name", "not node name", "Did you forget to add the node name itself? Or perhaps terminated the node before its child block?", :Error],
        [6...7, "No closing '}' for child block", "not closed", nil, :Error],
      ],
    ],
    [
      "node {\n",
      [
        [5...6, "No closing '}' for child block", "not closed", nil, :Error],
        [6...7, "Closing '}' was not found after nodes", "not closed", nil, :Error],
      ],
    ],
    [
      "node {\nnode2{{}}",
      [
        [13...14, "Found child block instead of node name", "not node name", "Did you forget to add the node name itself? Or perhaps terminated the node before its child block?", :Error],
        [5...6, "No closing '}' for child block", "not closed", nil, :Error],
        [6...16, "Closing '}' was not found after nodes", "not closed", nil, :Error],
      ],
    ],
  ].freeze

  def test_a_node_name_that_is_a_child_block_or_is_invalid
    assert_diagnostics BAD_NODE_NAME_TEST
  end

  def test_a_number_that_is_not_followed_by_a_terminator
    assert_diagnostics BAD_ENTRY_NUMBER_TEST
  end

  def test_a_quoted_string_that_is_not_closed_or_runs_over_a_line
    assert_diagnostics BAD_STRING_TEST
  end

  def test_a_child_block_that_is_not_closed_or_is_closed_twice
    assert_diagnostics BAD_CHILD_TEST
  end

  # The crate's tests read the failing text with its default build, where
  # `parse` and `from_str` read KDL 2 only. A build with `v1-fallback` reads
  # some of these as KDL 1 (a string may run over a line there), so it checks
  # `parse_v2`, and TestV1Fallback checks what the others do.
  READERS = Kdl::FEATURES.include?("v1-fallback") ? %i[parse_v2] : %i[parse parse_v2 from_str]

  private def assert_diagnostics(cases)
    cases.each do |input, expected|
      READERS.each do |parser|
        error = assert_raises(Kdl::KdlError, "#{parser} #{input.inspect}") { KdlDocument.public_send(parser, input) }

        assert_equal input, error.input
        assert_equal expected, error.diagnostics.map { |d| [d.span, d.message, d.label, d.help, d.severity] },
          "#{parser} #{input.inspect}"
      end
    end
  end
end

#--
# SPDX-SnippetEnd
#++
