# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# miette's `Diagnostic` on UsageErr (usage-lib 7.6.0 src/error.rs:208-244):
# each trait method answers what the crate's impl answers, or the trait's
# default (miette 7.6.0 src/protocol.rs:20-70).
class TestDiagnostic < Minitest::Test
  include UsageSuite

  E = U::Error::UsageErr
  M = U::Miette
  D = U::Docs::Markdown if U::FEATURES.include?("markdown")

  METHODS = %i[code severity help url source_code labels related diagnostic_source].freeze

  # A spec whose string does not end, which usage-lib's own test reads with
  # a miette reporter (src/miette.rs:436-465).
  UNTERMINATED = "name broken\nflag --output {\n  arg \"unterminated\n}\n"

  private def kdl_error
    assert_raises(E::KdlError) { spec(UNTERMINATED) }
  end

  private def span(offset, len)
    M::SourceSpan.from([offset, len])
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: usage-lib 7.6.0's test of the impl,
  #   src/error.rs:282-288

  def test_the_crates_test_of_the_code
    assert_equal "usage::shell", E::ShellError.new("failed").code
  end

  # SPDX-SnippetEnd

  def test_a_file_error_has_the_code_usage_file
    error = E::FileError.new(Errno::ENOENT.new, "missing.kdl")

    assert_equal "usage::file", error.code
    assert_predicate error.code, :frozen?
    assert_equal Encoding::UTF_8, error.code.encoding
  end

  # The variants whose impl keeps the trait's defaults (miette 7.6.0
  # src/protocol.rs:26-28, :33-35, :40-42, :47-49, :52-54, :57-59, :62-64,
  # :67-69), and the three with a code beside it.
  def test_every_other_variant_answers_nil_for_every_method
    [
      E::MissingArg.new("run"),
      E::Help.new("page"),
      E::InvalidSpec.new("spec"),
      E::VarArgTooFew.new(name: "files", min: 2, got: 1),
      E::UnknownEnv.new(prefix: "P_", names: ["P_A"]),
    ].each do |error|
      assert_equal [nil] * METHODS.size, METHODS.map { |name| error.public_send(name) }, error.class.to_s
    end
  end

  def test_a_variant_with_a_code_answers_nil_for_the_other_methods
    error = E::ShellError.new("failed")

    assert_equal [nil] * 7, (METHODS - [:code]).map { |name| error.public_send(name) }
  end

  # InvalidInput reads the NamedSource it holds, and labels its span with
  # its message (src/error.rs:215-232).
  def test_invalid_input_answers_its_named_source_and_one_label
    source = M::NamedSource.new("spec.kdl", "name oops\nbin x\n")
    error = E::InvalidInput.new("bad name", span(5, 4), source)

    assert_instance_of M::NamedSource, error.source_code
    assert_equal source, error.source_code
    assert_instance_of Enumerator, error.labels
    assert_equal [{ label: "bad name", span: 5...9, primary: false }], error.labels.to_a
    assert_equal "oops", error.source_code.inner.byteslice(error.labels.first[:span])
    assert_nil error.related
  end

  # InvalidFlag reads its input, a String, which has no name, and labels its
  # span with its reason.
  def test_invalid_flag_answers_its_input_and_one_label
    error = E::InvalidFlag.new(token: "--x", reason: "nope", span: span(4, 3), input: "run --x")

    assert_equal "run --x", error.source_code
    assert_instance_of String, error.source_code
    assert_predicate error.source_code, :frozen?
    assert_equal Encoding::UTF_8, error.source_code.encoding
    assert_equal [{ label: "nope", span: 4...7, primary: false }], error.labels.to_a
  end

  def test_a_source_keeps_every_line_and_line_ending
    ["", "a", "a\r\nb\r\n", "\n\n\n", "\r", "Best🎊est 1asdf 2"].each do |text|
      flag = E::InvalidFlag.new(token: "", reason: "", span: span(0, 0), input: text)
      input = E::InvalidInput.new("m", span(0, 0), M::NamedSource.new("n", text))

      assert_equal text, flag.source_code, text.inspect
      assert_equal M::NamedSource.new("n", text), input.source_code, text.inspect
    end
  end

  # Each call makes new Hashes, the caller's own, as each call of the
  # method makes new values in Rust.
  def test_each_call_of_labels_makes_new_hashes
    error = E::InvalidFlag.new(token: "--x", reason: "nope", span: span(4, 3), input: "run --x")
    first = error.labels.first
    second = error.labels.first

    refute_same first, second
    refute_predicate first, :frozen?
    assert_predicate first[:label], :frozen?
    first[:label] = "kind"

    assert_equal "nope", error.labels.first[:label]
  end

  # A KdlError lends the diagnostics it holds as the related ones
  # (src/error.rs:233-244, src/kdl/error.rs:52-63), and each answers its
  # severity, its help, its source, and one label (src/kdl/error.rs:91-118).
  def test_a_kdl_error_answers_each_diagnostic_it_holds
    error = kdl_error

    assert_instance_of Enumerator, error.related
    assert_equal [nil] * 7, (METHODS - [:related]).map { |name| error.public_send(name) }
    first = error.related.first

    assert_equal "Unexpected newline in single-line quoted string", first[:message]
    assert_equal :Error, first[:severity]
    assert_equal "You can make a string multi-line by wrapping it in '\"\"\"', with a newline immediately after the opening quotes.", first[:help]
    assert_equal UNTERMINATED, first[:source_code]
    assert_equal [nil, nil, nil], first.values_at(:code, :url, :related)
    assert_nil first[:diagnostic_source]
  end

  # The checks of usage-lib's test that a KDL syntax error works with a
  # miette reporter (src/miette.rs:436-465), through what the reporter
  # reads: the message, the label, the help, and where the label points,
  # which the reporter words as "line 3, columns 7 to 19".
  def test_a_kdl_error_gives_a_reporter_what_it_reads
    related = kdl_error.related.first
    label = related[:labels].first

    assert_equal "not quoted string", label[:label]
    assert_equal "\"unterminated", related[:source_code].byteslice(label[:span])
    assert_equal 3, related[:source_code].byteslice(0, label[:span].begin).count("\n") + 1
  end

  def test_each_related_diagnostic_answers_the_eight_methods_with_its_message
    related = kdl_error.related.first

    assert_equal %i[message code severity help url source_code labels related diagnostic_source].sort, related.keys.sort
    assert_instance_of Enumerator, related[:labels]
    assert_equal [{ label: "not quoted string", span: 34...47, primary: false }], related[:labels].to_a
    assert_predicate related[:message], :frozen?
  end

  # usage-lib 7.6.0 never lends a diagnostic that has a source of its own or
  # related ones, a primary label, or a named source, so the answers of one
  # that does are read from what the native layer would send for it, as the
  # trait allows (miette 7.6.0 src/protocol.rs:20-70).
  def test_a_lent_diagnostic_with_every_answer_is_a_hash_all_the_way_down
    inner = ["inner", nil, :Warning, "advice", "https://example.test/x", [:named, "n", "txt"], [["l", 0, 3, true]], nil, nil]
    report = U.const_get(:Diagnosis).read(["outer", "c", nil, nil, nil, nil, nil, [inner], inner]).report
    nested = report[:related].first

    assert_equal %w[outer c], report.values_at(:message, :code)
    assert_equal ["inner", nil, :Warning, "advice", "https://example.test/x", M::NamedSource.new("n", "txt")],
      nested.values_at(:message, :code, :severity, :help, :url, :source_code)
    assert_equal [{ label: "l", span: 0...3, primary: true }], nested[:labels].to_a
    assert_equal [nil, nil], nested.values_at(:related, :diagnostic_source)
    assert_equal nested.keys, report[:diagnostic_source].keys
    assert_equal "inner", report[:diagnostic_source][:message]
  end

  # An instance with no variant and no fields, as a variant that a later
  # usage-lib adds would be, has no Rust value to ask.
  def test_an_error_with_no_rust_value_raises
    error = assert_raises(TypeError) { E.allocate.code }

    assert_equal "Ferro::UsageLib::Error::UsageErr has no Rust value to answer miette's Diagnostic methods", error.message
  end

  # Only the Markdown renderer raises a TeraError; Rust tests check the
  # other builds.
  if U::FEATURES.include?("markdown")
    def test_a_tera_error_answers_the_defaults
      error = assert_raises(E::TeraError) do
        D::MarkdownRenderer.new(spec(%(bin "ex"\n))).with_template(D::MarkdownTemplate::Spec, "{{").render_spec
      end

      assert_equal [nil] * 8, METHODS.map { |name| error.public_send(name) }
    end
  end
end
