# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# miette's `Diagnostic` on KdlDiagnostic (kdl 6.7.1 src/error.rs:99-118):
# each trait method answers what the crate's impl answers, or the trait's
# default (miette 7.6.0 src/protocol.rs:20-70).
class TestKdlDiagnosticDiagnostic < Minitest::Test
  include KdlSuite

  private def failure(input)
    KdlDocument.parse(input)
  rescue Kdl::KdlError => error
    error
  end

  private def cute
    Kdl::KdlDiagnostic.new(input: "Catastrophic failure!!!", span: 0...3, message: nil, label: "cute",
      help: "try harder?", severity: :Error)
  end

  # kdl's own `kdl_diagnostic` test (src/error.rs:176-212), its
  # `Diagnostic` half.
  def test_the_crates_kdl_diagnostic_test
    diagnostic = cute

    assert_equal "Unexpected error", diagnostic.to_s
    labels = diagnostic.labels.to_a

    assert_equal 1, labels.size
    assert_equal "cute", labels[0][:label]
    assert_equal "Cat", diagnostic.source_code.byteslice(labels[0][:span])
    assert_equal "try harder?", Kdl::KdlDiagnostic.help(diagnostic)
    assert_equal :Error, Kdl::KdlDiagnostic.severity(diagnostic)
  end

  # `labels` yields one span, labeled `here` where `label` is `nil`
  # (src/error.rs:112-117), and never primary.
  def test_labels_yield_the_span_with_its_label_or_here
    diagnostic = failure("foo 1.").diagnostics.first

    assert_instance_of Enumerator, diagnostic.labels
    assert_equal [{ label: "not float", span: 4...6, primary: false }], diagnostic.labels.to_a
    assert_equal [{ label: "here", span: 0...3, primary: false }], cute.with(label: nil).labels.to_a
  end

  # Each call makes new Hashes, the caller's own, holding the label as
  # frozen text, as `LabeledSpan::label` lends it.
  def test_each_call_of_labels_makes_new_hashes
    diagnostic = cute
    first = diagnostic.labels.first
    second = diagnostic.labels.first

    refute_same first, second
    refute_predicate first, :frozen?
    assert_predicate first[:label], :frozen?
    first[:label] = "kind"

    assert_equal "cute", diagnostic.labels.first[:label]
  end

  # `source_code` is the input the diagnostic holds (src/error.rs:100-102).
  def test_source_code_is_the_input
    diagnostic = failure("Best🎊est 1asdf 2").diagnostics.first

    assert_equal "Best🎊est 1asdf 2", diagnostic.source_code
    assert_predicate diagnostic.source_code, :frozen?
    assert_equal Encoding::UTF_8, diagnostic.source_code.encoding
    assert_equal "1asdf", diagnostic.source_code.byteslice(diagnostic.labels.first[:span])
  end

  def test_source_code_keeps_every_line_and_line_ending
    text = "a\r\nb\nc\n"

    assert_equal text, cute.with(input: text).source_code
    assert_equal "", cute.with(input: "", span: 0...0).source_code
  end

  # `help` and `severity` are both public fields and trait methods. The
  # field keeps the name on the instance, and the trait method is a class
  # method, as Rust's `KdlDiagnostic::help(&diagnostic)` spells it; both
  # answer the same value.
  def test_help_and_severity_as_trait_methods_take_the_diagnostic
    warning = cute.with(help: nil, severity: :Warning)

    assert_nil Kdl::KdlDiagnostic.help(warning)
    assert_equal :Warning, Kdl::KdlDiagnostic.severity(warning)
    assert_equal :Advice, Kdl::KdlDiagnostic.severity(cute.with(severity: :Advice))
    assert_equal "try harder?", cute.help
    assert_equal :Error, cute.severity
  end

  def test_the_trait_methods_as_class_methods_take_only_a_diagnostic
    assert_raises(TypeError) { Kdl::KdlDiagnostic.help("try harder?") }
    assert_raises(TypeError) { Kdl::KdlDiagnostic.severity(nil) }
  end

  # The trait's defaults, which kdl's impl keeps (miette 7.6.0
  # src/protocol.rs:26-28, :47-49, :62-64, :67-69).
  def test_the_methods_kdl_leaves_to_the_trait_answer_nil
    diagnostic = failure("foo 1.").diagnostics.first

    assert_nil diagnostic.code
    assert_nil diagnostic.url
    assert_nil diagnostic.related
    assert_nil diagnostic.diagnostic_source
  end

  # The answers come from the crate's impl, through the value Rust builds
  # from the fields, so a value it cannot build raises as `debug` does.
  def test_a_value_rust_cannot_build_raises_as_debug_does
    odd = cute.with(severity: :Fatal)

    assert_raises(ArgumentError) { odd.labels }
    assert_raises(ArgumentError) { Kdl::KdlDiagnostic.severity(odd) }
    assert_raises(TypeError) { cute.with(message: 1).source_code }
  end

  def test_a_diagnostic_stays_a_frozen_value
    diagnostic = cute
    diagnostic.labels.to_a

    assert_predicate diagnostic, :frozen?
    assert_equal %i[input span message label help severity], Kdl::KdlDiagnostic.members
  end
end

# miette's `Diagnostic` on KdlError (kdl 6.7.1 src/error.rs:52-62): the
# input as the source code and the diagnostics as the related ones, with the
# trait's defaults for the rest (miette 7.6.0 src/protocol.rs:20-70).
class TestKdlErrorDiagnostic < Minitest::Test
  include KdlSuite

  private def failure(input)
    KdlDocument.parse(input)
  rescue Kdl::KdlError => error
    error
  end

  private def blank
    Kdl::KdlDiagnostic.new(input: "", span: 0...0, message: nil, label: nil, help: nil, severity: :Error)
  end

  # kdl's own `kdl_error` test (src/error.rs:142-173), its `Diagnostic`
  # half.
  def test_the_crates_kdl_error_test
    error = Kdl::KdlError.new(input: "bark? i guess?", diagnostics: [blank, blank])

    assert_equal "Failed to parse KDL document", error.message
    assert_equal 2, error.related.to_a.size
    assert_equal "bark?", error.source_code.byteslice(0...5)
  end

  # `related` yields each diagnostic, in order, equal to `diagnostics`.
  def test_related_yields_every_diagnostic
    error = failure("a \"b\\q\nc\"")

    assert_instance_of Enumerator, error.related
    assert_equal 3, error.related.to_a.size
    assert_equal error.diagnostics, error.related.to_a
    assert_equal [], Kdl::KdlError.new(input: "x", diagnostics: []).related.to_a
  end

  # A related diagnostic is the KdlDiagnostic itself, whatever its fields,
  # those the trait shows alike included: no message and no label.
  def test_related_keeps_each_diagnostic_exactly
    diagnostics = [
      blank,
      blank.with(input: "x", message: "Unexpected error", label: "here", severity: :Advice),
      blank.with(input: "y z", span: 2...3, help: "h", severity: :Warning),
    ]
    error = Kdl::KdlError.new(input: "z", diagnostics:)

    assert_equal diagnostics, error.related.to_a
    assert_equal diagnostics.map(&:debug), error.related.map(&:debug)
  end

  def test_source_code_is_the_input
    error = failure("Best🎊est 1asdf 2")

    assert_equal error.input, error.source_code
    assert_predicate error.source_code, :frozen?
  end

  def test_the_methods_kdl_leaves_to_the_trait_answer_nil
    error = failure("foo 1.")

    assert_nil error.code
    assert_nil error.severity
    assert_nil error.help
    assert_nil error.url
    assert_nil error.labels
    assert_nil error.diagnostic_source
  end

  def test_a_diagnostic_rust_cannot_build_raises_as_debug_does
    odd = blank.with(severity: :Fatal)

    assert_raises(ArgumentError) { Kdl::KdlError.new(input: "", diagnostics: [odd]).related }
  end
end

# miette's `Diagnostic` on kdl's `de::Error` (kdl 6.7.1 src/de.rs:287-313):
# its severity is always `Error`, its source code and its span are its
# parse's where it has them, and its related diagnostics are its parse's.
class TestDeErrorDiagnostic < Minitest::Test
  include KdlSuite

  De = Ferro::Kdl::De

  private def parse_error(text)
    KdlDocument.parse(text)
  rescue Kdl::KdlError => error
    error
  end

  # The error of a parse: its input, the first diagnostic's span with the
  # first diagnostic's label, which stays `nil` where that has none, and
  # every diagnostic as a related one (src/de.rs:321-334).
  def test_the_error_of_a_parse_answers_its_input_span_and_diagnostics
    text = "a \"b\\q\nc\""
    error = assert_raises(De::Error) { De.from_str(text) }
    parsed = parse_error(text)

    assert_equal :Error, error.severity
    assert_equal text, error.source_code
    assert_predicate error.source_code, :frozen?
    assert_equal [{ label: "not quoted string", span: 2...6, primary: false }], error.labels.to_a
    assert_equal parsed.diagnostics, error.related.to_a
    assert_nil error.code
    assert_nil error.help
    assert_nil error.url
    assert_nil error.diagnostic_source
  end

  def test_from_answers_as_the_error_of_a_parse_does
    unlabeled = Kdl::KdlDiagnostic.new(input: "x", span: 0...1, message: "m", label: nil, help: nil, severity: :Error)
    error = De::Error.from(Kdl::KdlError.new(input: "x", diagnostics: [unlabeled]))

    assert_equal [{ label: nil, span: 0...1, primary: false }], error.labels.to_a
    assert_equal [unlabeled], error.related.to_a
    assert_equal "x", error.source_code
  end

  # With no diagnostics there is no span, so no label, and no related
  # diagnostic (src/de.rs:297-312).
  def test_an_error_from_no_diagnostics_has_only_its_source
    error = De::Error.from(Kdl::KdlError.new(input: "x", diagnostics: []))

    assert_equal "x", error.source_code
    assert_nil error.labels
    assert_nil error.related
    assert_equal :Error, error.severity
  end

  # serde's `custom` error, and the constructors built on it, hold only the
  # message.
  def test_an_error_made_with_a_message_has_no_source_labels_or_related
    [De::Error.new("expected a port"), De::Error.missing_field("port")].each do |error|
      assert_equal :Error, error.severity
      assert_nil error.source_code
      assert_nil error.labels
      assert_nil error.related
      assert_nil error.code
    end
  end

  def test_each_call_answers_new_hashes
    error = assert_raises(De::Error) { De.from_str("foo 1.") }
    first = error.labels.first
    first[:label] = "changed"

    assert_equal "not float", error.labels.first[:label]
    refute_same error.related.first, error.related.first
  end

  def test_an_error_made_by_a_subclass_answers_too
    subclass = Class.new(De::Error)

    assert_equal "x", subclass.from(Kdl::KdlError.new(input: "x", diagnostics: [])).source_code
    assert_equal :Error, subclass.new("m").severity
  end
end
