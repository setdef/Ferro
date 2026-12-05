# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlError#debug and KdlDiagnostic#debug, the crate's derived `Debug`
# (kdl 6.7.1 src/error.rs:36 and :67). Each expected text is what a Rust
# program on kdl 6.7.1 and miette 7.6.0 prints with `{:?}` for the same
# value, pinned verbatim.
class TestErrorDebug < Minitest::Test
  include KdlSuite

  # Parse "node 1asdf 2".
  INTEGER_DIAGNOSTIC = <<~DEBUG.chomp
    KdlDiagnostic { input: "node 1asdf 2", span: SourceSpan { offset: SourceOffset(5), length: 5 }, message: Some("Expected integer"), label: Some("not integer"), help: Some("A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?"), severity: Error }
  DEBUG

  INTEGER_ERROR = "KdlError { input: \"node 1asdf 2\", diagnostics: [#{INTEGER_DIAGNOSTIC}] }".freeze

  # Parse "foo 1.", whose diagnostic has no help.
  FLOAT_DIAGNOSTIC = <<~DEBUG.chomp
    KdlDiagnostic { input: "foo 1.", span: SourceSpan { offset: SourceOffset(4), length: 2 }, message: Some("Non-digit character found after the '.' of a float"), label: Some("not float"), help: None, severity: Error }
  DEBUG

  # Parse "Best🎊est 1asdf 2": Rust prints the emoji as it is.
  EMOJI_DIAGNOSTIC = <<~DEBUG.chomp
    KdlDiagnostic { input: "Best🎊est 1asdf 2", span: SourceSpan { offset: SourceOffset(12), length: 5 }, message: Some("Expected integer"), label: Some("not integer"), help: Some("A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?"), severity: Error }
  DEBUG

  # Parse "a \"b\\q\nc\"", which fails with three diagnostics, and whose
  # input Rust escapes.
  ESCAPED_ERROR = <<~'DEBUG'.chomp
    KdlError { input: "a \"b\\q\nc\"", diagnostics: [KdlDiagnostic { input: "a \"b\\q\nc\"", span: SourceSpan { offset: SourceOffset(2), length: 4 }, message: Some("Expected quoted string"), label: Some("not quoted string"), help: None, severity: Error }, KdlDiagnostic { input: "a \"b\\q\nc\"", span: SourceSpan { offset: SourceOffset(7), length: 2 }, message: Some("Expected identifier string"), label: Some("not identifier string"), help: Some("A valid value was partially parsed, but was not followed by a value terminator. Did you want a space here?"), severity: Error }, KdlDiagnostic { input: "a \"b\\q\nc\"", span: SourceSpan { offset: SourceOffset(7), length: 2 }, message: Some("Found invalid node name"), label: Some("not node name"), help: Some("This can be any string type, including a quoted, raw, or multiline string, as well as a plain identifier string."), severity: Error }] }
  DEBUG

  # The values built by hand in the Rust program: a warning with a span of
  # 2...5, and an advice with an inclusive span of 0..0 over another text.
  WARNING_DIAGNOSTIC = <<~'DEBUG'.chomp
    KdlDiagnostic { input: "x \"q\"\n", span: SourceSpan { offset: SourceOffset(2), length: 3 }, message: Some("m \"q\"\n"), label: None, help: Some("h"), severity: Warning }
  DEBUG

  ADVICE_DIAGNOSTIC = <<~DEBUG.chomp
    KdlDiagnostic { input: "y", span: SourceSpan { offset: SourceOffset(0), length: 1 }, message: None, label: Some("l"), help: None, severity: Advice }
  DEBUG

  private def failure(input)
    KdlDocument.parse(input)
  rescue Kdl::KdlError => error
    error
  end

  private def warning
    Kdl::KdlDiagnostic.new(input: "x \"q\"\n", span: 2...5, message: "m \"q\"\n", label: nil, help: "h",
      severity: :Warning)
  end

  private def advice
    Kdl::KdlDiagnostic.new(input: "y", span: 0..0, message: nil, label: "l", help: nil, severity: :Advice)
  end

  def test_a_parse_errors_debug_is_the_crates_derived_debug
    assert_equal INTEGER_ERROR, failure("node 1asdf 2").debug
    assert_equal ESCAPED_ERROR, failure("a \"b\\q\nc\"").debug
  end

  def test_a_parse_errors_diagnostics_have_the_crates_derived_debug
    assert_equal INTEGER_DIAGNOSTIC, failure("node 1asdf 2").diagnostics.first.debug
    assert_equal FLOAT_DIAGNOSTIC, failure("foo 1.").diagnostics.first.debug
    assert_equal EMOJI_DIAGNOSTIC, failure("Best🎊est 1asdf 2").diagnostics.first.debug
  end

  def test_a_diagnostic_with_no_help_prints_none_and_one_with_help_prints_some
    assert_includes failure("foo 1.").diagnostics.first.debug, "help: None,"
    assert_includes failure("node 1asdf 2").diagnostics.first.debug, "help: Some(\"A valid value"
  end

  def test_an_errors_debug_lists_each_diagnostics_debug
    error = failure("a \"b\\q\nc\"")

    assert_equal 3, error.diagnostics.size
    assert_equal "KdlError { input: #{error.input.dump}, diagnostics: " \
      "[#{error.diagnostics.map(&:debug).join(', ')}] }", error.debug
  end

  def test_a_hand_built_diagnostic_has_debug_with_each_severity_and_span_shape
    assert_equal WARNING_DIAGNOSTIC, warning.debug
    assert_equal ADVICE_DIAGNOSTIC, advice.debug
  end

  def test_a_hand_built_error_has_debug
    error = Kdl::KdlError.new(input: "x \"q\"\n", diagnostics: [warning, advice])

    assert_equal "KdlError { input: \"x \\\"q\\\"\\n\", diagnostics: [#{WARNING_DIAGNOSTIC}, #{ADVICE_DIAGNOSTIC}] }",
      error.debug
  end

  def test_an_error_with_no_diagnostics_has_debug
    assert_equal 'KdlError { input: "", diagnostics: [] }', Kdl::KdlError.new(input: "", diagnostics: []).debug
  end

  def test_debug_is_the_crates_text_and_inspect_stays_rubys
    error = failure("node 1asdf 2")

    refute_equal error.debug, error.inspect
    assert_includes error.diagnostics.first.inspect, "Ferro::Kdl::KdlDiagnostic"
  end

  def test_a_severity_miette_has_no_variant_for_raises_argument_error
    odd = Kdl::KdlDiagnostic.new(input: "y", span: 0...0, message: nil, label: nil, help: nil, severity: :Fatal)

    error = assert_raises(ArgumentError) { odd.debug }
    assert_match(/severity/, error.message)
    assert_raises(ArgumentError) { Kdl::KdlError.new(input: "y", diagnostics: [odd]).debug }
  end

  def test_a_field_of_the_wrong_type_raises_type_error_where_the_diagnostic_is_made
    assert_raises(TypeError) do
      Kdl::KdlDiagnostic.new(input: "y", span: 0...0, message: 1, label: nil, help: nil, severity: :Error)
    end
  end
end
