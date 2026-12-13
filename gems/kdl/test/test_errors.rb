# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# KdlError, which kdl returns in Err and the gem raises, and KdlDiagnostic,
# which it holds (gems/kdl/docs/contributors/design.md, "Errors").
class TestErrors < Minitest::Test
  include KdlSuite

  INPUT = "node 1asdf 2"

  private def failure(input = INPUT)
    KdlDocument.parse(input)
  rescue Kdl::KdlError => error
    error
  end

  def test_the_message_is_the_crates_display_text
    assert_equal "Failed to parse KDL document", failure.message
    assert_kind_of StandardError, failure
  end

  def test_the_error_holds_the_input_and_each_diagnostic_frozen
    error = failure

    assert_equal INPUT, error.input
    assert_predicate error.input, :frozen?
    assert_equal Encoding::UTF_8, error.input.encoding
    assert_predicate error.diagnostics, :frozen?
    assert_equal 1, error.diagnostics.size
    assert_instance_of Kdl::KdlDiagnostic, error.diagnostics.first
  end

  def test_a_diagnostic_is_a_frozen_value_with_the_crates_fields
    diagnostic = failure.diagnostics.first

    assert_equal %i[input span message label help severity], Kdl::KdlDiagnostic.members
    assert_predicate diagnostic, :frozen?
    assert_equal 5...10, diagnostic.span
    assert_equal "Expected integer", diagnostic.message
    assert_equal "not integer", diagnostic.label
    assert_equal :Error, diagnostic.severity
    assert_equal "Expected integer", diagnostic.to_s
    [diagnostic.input, diagnostic.message, diagnostic.label, diagnostic.help].each do |text|
      assert_predicate text, :frozen?
    end
  end

  def test_a_diagnostics_input_is_the_errors_input
    error = failure

    assert_same error.input, error.diagnostics.first.input
  end

  def test_a_diagnostic_without_help_or_a_message_has_nil_and_displays_unexpected_error
    assert_nil failure("node 1.asdf 2").diagnostics.first.help
    bare = Kdl::KdlDiagnostic.new(input: "x", span: 0...0, message: nil, label: nil, help: nil, severity: :Error)

    assert_equal "Unexpected error", bare.to_s
  end

  def test_a_span_reads_the_text_it_names_by_bytes
    input = "Best🎊est 1asdf 2"
    diagnostic = failure(input).diagnostics.first

    assert_equal "1asdf", input.byteslice(diagnostic.span)
    assert_equal "1asdf", failure(input).input.byteslice(diagnostic.span)
    refute_equal "1asdf", input[diagnostic.span]
  end

  # kdl 6.7.1 reports a block comment that never ends after a value as
  # "Expected integer" at the value, not at the comment. A Rust program on
  # kdl 6.7.1 prints the same message, label, help, severity, and span, so
  # the gem passes kdl's report through (setdef/Ferro#414).
  def test_an_unterminated_block_comment_after_a_value_is_reported_at_the_value_as_kdl_reports_it
    diagnostic = failure("a 1 /* oops").diagnostics.first

    assert_equal "Expected integer", diagnostic.message
    assert_equal "not integer", diagnostic.label
    assert_equal "A valid value was partially parsed, but was not followed by a value terminator. " \
      "Did you want a space here?", diagnostic.help
    assert_equal :Error, diagnostic.severity
    assert_equal 2...3, diagnostic.span
  end

  def test_errors_compare_by_input_and_diagnostics_as_the_derive_does
    assert_equal failure, failure
    refute_equal failure, failure("node 0x1asdf 2")
    refute_equal failure, failure("node 1asdf 3")
    refute_equal failure, "Failed to parse KDL document"
    refute_equal failure, failure.message
    refute_equal failure, Kdl::KdlError.new(input: INPUT, diagnostics: [])
    refute_equal failure, Kdl::KdlError.new(input: "#{INPUT}\n", diagnostics: failure.diagnostics)
    assert_equal Kdl::KdlError.new(input: +"a", diagnostics: []), Kdl::KdlError.new(input: "a", diagnostics: [].freeze)
  end

  def test_errors_do_not_hash_by_value_since_the_crate_derives_no_hash
    error = failure
    other = failure

    assert_equal error, other
    refute error.eql?(other)
    refute_equal error.hash, other.hash
    assert error.eql?(error)
  end

  def test_diagnostics_compare_by_fields_and_hash_by_identity
    one = failure.diagnostics.first
    other = failure.diagnostics.first

    assert_equal one, other
    refute one.eql?(other)
    refute_equal one.hash, other.hash
    assert one.eql?(one)
    assert_equal one.hash, one.hash
    refute_equal one, failure("node 0x1asdf 2").diagnostics.first
  end

  def test_a_diagnostic_is_not_an_exception
    refute_kind_of Exception, failure.diagnostics.first
  end

  def test_an_error_made_by_hand_takes_its_input_and_diagnostics_by_name
    diagnostic = Kdl::KdlDiagnostic.new(input: "a", span: 0...1, message: "m", label: "l", help: "h", severity: :Warning)
    error = Kdl::KdlError.new(input: "a", diagnostics: [diagnostic])

    assert_equal [diagnostic], error.diagnostics
    assert_equal :Warning, error.diagnostics.first.severity
    assert_raises(ArgumentError) { Kdl::KdlError.new("a", []) }
  end

  def test_an_error_made_by_hand_refuses_a_field_of_the_wrong_class_at_once
    diagnostic = failure.diagnostics.first

    [5, nil, :a, ["a"]].each do |input|
      assert_raises(TypeError) { Kdl::KdlError.new(input:, diagnostics: []) }
    end
    ["abc", nil, {}, 5].each do |diagnostics|
      assert_raises(TypeError) { Kdl::KdlError.new(input: "a", diagnostics:) }
    end
    [1, "x", nil].each do |item|
      assert_raises(TypeError) { Kdl::KdlError.new(input: "a", diagnostics: [diagnostic, item]) }
    end
  end

  def test_an_error_made_by_hand_keeps_the_input_it_was_given
    assert_equal "5", Kdl::KdlError.new(input: "5", diagnostics: []).input
  end

  def test_a_diagnostic_made_by_hand_refuses_a_field_of_the_wrong_class_at_once
    fields = { input: "a", span: 0...1, message: "m", label: "l", help: "h", severity: :Warning }
    wrongs = {
      input: [5, nil, :a],
      span: ["0...1", nil, 0.5, 0.5..1],
      message: [1, :m],
      label: [1, :l],
      help: [1, :h],
      severity: ["Error", nil, 1],
    }

    refute_nil Kdl::KdlDiagnostic.new(**fields)
    wrongs.each do |field, values|
      values.each do |wrong|
        changed = fields.merge(field => wrong)

        assert_raises(TypeError, "#{field}: #{wrong.inspect}") { Kdl::KdlDiagnostic.new(**changed) }
        assert_raises(TypeError, "#{field}: #{wrong.inspect}") { Kdl::KdlDiagnostic.new(*changed.values) }
        assert_raises(TypeError, "#{field}: #{wrong.inspect}") { Kdl::KdlDiagnostic.new(**fields).with(field => wrong) }
      end
    end
  end

  # A bare `rescue` catches only a StandardError, so a caller who rescues
  # the gem's base error that way, or any raise of it, relies on this.
  def test_the_base_error_is_a_standard_error
    assert_operator Kdl::Error, :<, StandardError

    caught = begin
      raise Kdl::Error, "kdl panicked: boom"
    rescue => error
      error
    end

    assert_same Kdl::Error, caught.class
  end

  def test_an_error_copies_as_a_ruby_exception_does
    error = failure

    assert_equal error, error.dup
    assert_equal error, error.clone
    refute_same error, error.dup
  end

  def test_a_raised_error_can_be_rescued_as_a_standard_error_and_shows_its_diagnostics_message
    raised = begin
      KdlDocument.parse(INPUT)
    rescue => error
      error
    end

    assert_instance_of Kdl::KdlError, raised
    assert_includes raised.detailed_message, "Failed to parse KDL document"
  end
end
