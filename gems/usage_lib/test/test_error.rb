# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage's errors as Ruby classes (usage-lib 7.6.0 src/error.rs, src/miette.rs).
class TestError < Minitest::Test
  include UsageSuite

  E = Ferro::UsageLib::Error
  M = Ferro::UsageLib::Miette

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the Display texts of usage-lib 7.6.0's UsageErr,
  #   src/error.rs:21-166

  def test_a_struct_variant_takes_its_fields_by_name
    span = M::SourceSpan.from([0, 5])
    error = E::UsageErr::InvalidFlag.new(token: "--jsn", reason: "unknown", span:, input: "--jsn")

    assert_equal "Invalid flag `--jsn`: unknown", error.message
    assert_equal "--jsn", error.token
    assert_equal "unknown", error.reason
    assert_equal span, error.span
    assert_equal "--jsn", error.input
    assert_equal 'InvalidFlag { token: "--jsn", reason: "unknown", span: SourceSpan { offset: SourceOffset(0), len: 5 }, input: "--jsn" }',
      error.debug
    refute_respond_to error, :deconstruct
  end

  def test_a_tuple_variant_takes_its_fields_in_order
    error = E::UsageErr::MissingFlag.new("name")

    assert_equal "Missing required flag: --name <name>", error.message
    assert_equal ["name"], error.deconstruct
    assert_equal ["name"], error.to_a
    assert_equal 'MissingFlag("name")', error.debug
    assert_pattern { error => E::UsageErr::MissingFlag["name"] }
    assert_equal "`run` needs a subcommand: one of a, b", E::UsageErr::MissingSubcommand.new("run", "a, b").message
  end

  def test_unknown_env_counts_its_names
    one = E::UsageErr::UnknownEnv.new(prefix: "P_", names: ["P_A"])
    two = E::UsageErr::UnknownEnv.new(prefix: "P_", names: %w[P_A P_B])

    assert_equal "Unknown environment variable under P_: P_A", one.message
    assert_equal "Unknown environment variables under P_: P_A, P_B", two.message
  end

  def test_variants_that_hold_another_error
    errno = Errno::ENOENT.new
    file = E::UsageErr::FileError.new(errno, "spec.kdl")

    assert file.message.end_with?("(os error #{Errno::ENOENT::Errno})\nFile: spec.kdl"), file.message
    assert_equal [errno, "spec.kdl"], file.deconstruct
    assert_equal "Invalid usage config: bad", E::UsageErr::Miette.new(M::MietteError.new("bad")).message
    assert_equal "invalid enum value `x`", E::UsageErr::Strum.new(E::EnumParseError.new("x")).message
    assert_equal ["\xFF".b], E::UsageErr::FromUtf8Error.new("\xFF".b).deconstruct
  end

  # SPDX-SnippetEnd

  # Each variant with named fields answers them by usage's names, as Rust's
  # `UsageErr::MissingGroup { group, members }` pattern gives them
  # (src/error.rs:20-169; docs/contributors/design/translation.md, "a
  # variant's fields with names").
  def test_each_struct_variant_answers_its_fields_by_name
    span = M::SourceSpan.from([0, 5])
    named = {
      E::UsageErr::InvalidFlag.new(token: "--jsn", reason: "unknown", span:, input: "--jsn") =>
        { token: "--jsn", reason: "unknown", span:, input: "--jsn" },
      E::UsageErr::MissingGroup.new(group: "g", members: "a, b") => { group: "g", members: "a, b" },
      E::UsageErr::MissingClauseArg.new(clause: "c", instance: 2, arg: "x") => { clause: "c", instance: 2, arg: "x" },
      E::UsageErr::VarArgTooFew.new(name: "files", min: 2, got: 1) => { name: "files", min: 2, got: 1 },
      E::UsageErr::VarArgTooMany.new(name: "files", max: 2, got: 3) => { name: "files", max: 2, got: 3 },
      E::UsageErr::VarFlagTooFew.new(name: "tag", min: 2, got: 1) => { name: "tag", min: 2, got: 1 },
      E::UsageErr::VarFlagTooMany.new(name: "tag", max: 2, got: 3) => { name: "tag", max: 2, got: 3 },
      E::UsageErr::InvalidValue.new(name: "n", value: "x", reason: "not a number") =>
        { name: "n", value: "x", reason: "not a number" },
      E::UsageErr::UnknownEnv.new(prefix: "P_", names: %w[P_A P_B]) => { prefix: "P_", names: %w[P_A P_B] },
    }

    assert_equal 9, named.size
    named.each do |error, fields|
      assert_equal fields, error.deconstruct_keys(nil), error.class.name
      assert_equal fields, error.deconstruct_keys(fields.keys.first(1))
      refute_respond_to error, :deconstruct
      fields.each { |name, value| assert_equal value, error.public_send(name) }
    end
  end

  def test_a_struct_variant_matches_by_name
    error = E::UsageErr::VarArgTooMany.new(name: "files", max: 2, got: 3)

    matched = case error
    in E::UsageErr::VarArgTooMany(name: "files", max:, got:) then [max, got]
    end

    assert_equal [2, 3], matched
    refute_pattern { error => E::UsageErr::VarArgTooMany(max: 3) }
  end

  def test_a_tuple_variant_answers_no_names
    refute_respond_to E::UsageErr::MissingFlag.new("name"), :deconstruct_keys
  end

  def test_fields_of_the_wrong_type_raise_type_error
    assert_raises(TypeError) { E::UsageErr::MissingFlag.new(1) }
    assert_raises(TypeError) { E::UsageErr::IO.new("not an error") }
    assert_raises(TypeError) { E::UsageErr::FromUtf8Error.new("valid") }
    assert_raises(ArgumentError) { E::UsageErr::MissingFlag.new }
    assert_raises(ArgumentError) { E::UsageErr::MissingGroup.new(group: "g") }
    assert_raises(ArgumentError) { E::UsageErr::MissingGroup.new(group: "g", members: "a", extra: 1) }
  end

  # usage-lib 7.6.0 derives `From` for the four variants whose field has a
  # Ruby value (src/error.rs:77, :80, :83, :86); the table's `From` row makes
  # each a class method, and the rows for the field's types say what it takes.
  def test_from_makes_the_variant_that_holds_the_source
    cause = M::MietteError.new("bad")
    word = E::EnumParseError.new("maybe")
    missing = Errno::ENOENT.new("spec.kdl")
    failed = IOError.new("closed stream")
    made = {
      E::UsageErr::Miette => E::UsageErr.from(cause),
      E::UsageErr::Strum => E::UsageErr.from(word),
      E::UsageErr::IO => E::UsageErr.from(missing),
      E::UsageErr::FromUtf8Error => E::UsageErr.from("deploy \xFF".b),
    }

    made.each { |variant, error| assert_instance_of variant, error }
    assert_same cause, made.fetch(E::UsageErr::Miette).to_a.first
    assert_same word, made.fetch(E::UsageErr::Strum).to_a.first
    assert_same missing, made.fetch(E::UsageErr::IO).to_a.first
    assert_equal ["deploy \xFF".b], made.fetch(E::UsageErr::FromUtf8Error).to_a
    assert_equal "Invalid usage config: bad", made.fetch(E::UsageErr::Miette).message
    assert_equal "invalid enum value `maybe`", made.fetch(E::UsageErr::Strum).message
    assert_equal E::UsageErr::IO.new(missing).message, made.fetch(E::UsageErr::IO).message
    assert_equal "invalid utf-8 sequence of 1 bytes from index 7", made.fetch(E::UsageErr::FromUtf8Error).message
    assert_same failed, E::UsageErr.from(failed).to_a.first
  end

  def test_from_takes_what_each_source_type_stands_for_and_no_other_class
    [nil, 1, :bad, ArgumentError.new("x"), E::UsageErr::MissingArg.new("x"), E.new("x")].each do |other|
      error = assert_raises(TypeError, other.inspect) { E::UsageErr.from(other) }

      assert_match(/\Awrong argument type #{other.class} \(expected /, error.message)
    end
  end

  # Rust's FromUtf8Error holds bytes that are not UTF-8, so a String that is
  # UTF-8 stands for no value.
  def test_from_refuses_a_string_that_is_utf8
    assert_raises(TypeError) { E::UsageErr.from("valid utf-8") }
  end

  def test_from_answers_the_same_variant_whichever_class_receives_it
    cause = M::MietteError.new("bad")

    assert_instance_of E::UsageErr::Miette, E::UsageErr::MissingArg.from(cause)
  end

  def test_an_error_no_rust_value_stands_for_raises_type_error
    assert_raises(TypeError) { E::UsageErr.new }
    assert_raises(TypeError) { E::UsageErr::TeraError.new(nil) } if U::FEATURES.include?("cli-help")
    assert_raises(TypeError) { E::UsageErr::KdlError.new(nil) }
    assert_raises(ArgumentError) { M::Error.new }
  end

  def test_no_error_class_of_usages_is_the_gems_base
    [E::UsageErr, E::EnumParseError, M::Error, M::MietteError].each { |klass| refute_operator klass, :<, E }
    assert_operator E, :<, StandardError
  end

  def test_enum_parse_error_and_miette_error
    error = E::EnumParseError.new("maybe")

    assert_equal "invalid enum value `maybe`", error.message
    assert_equal ["maybe"], error.deconstruct
    assert_equal 'EnumParseError("maybe")', error.debug
    assert_equal 'MietteError("bad")', M::MietteError.new("bad").debug
    refute_respond_to M::MietteError.new("bad"), :deconstruct
  end

  def test_source_span_and_offset
    span = M::SourceSpan.new(M::SourceOffset.from(3), 2)

    assert_equal [3, 2], [span.offset, span.len]
    refute span.is_empty
    assert M::SourceSpan.default.is_empty
    assert_equal span, M::SourceSpan.from(3...5)
    assert_equal span, M::SourceSpan.from(3..4)
    assert_equal 0, M::SourceSpan.from(5...3).len
    assert_same span, span.dup
    assert_raises(ArgumentError) { span.clone(freeze: false) }
    assert_equal "SourceSpan { offset: SourceOffset(3), len: 2 }", span.debug
    assert_equal "SourceOffset(3)", M::SourceOffset.from(3).debug
    assert_equal M::SourceOffset.from(0), M::SourceOffset.default
    assert_raises(RangeError) { M::SourceOffset.from(-1) }
    assert_raises(TypeError) { M::SourceSpan.new(3, 2) }
  end

  def test_an_offset_and_a_length_hold_what_a_usize_holds
    largest = (2 ** 64) - 1

    assert_equal largest, M::SourceSpan.from([largest, largest]).len
    assert_raises(RangeError) { M::SourceOffset.from(largest + 1) }
    assert_raises(RangeError) { M::SourceSpan.from([0, largest + 1]) }
    assert_raises(RangeError) { M::SourceSpan.from(0..largest) }
    assert_raises(TypeError) { M::SourceOffset.from("3") }
    assert_raises(TypeError) { M::SourceSpan.from([0, "2"]) }
    assert_raises(TypeError) { M::SourceSpan.from([nil, 2]) }
  end

  def test_named_source
    source = M::NamedSource.new(:spec, "bin x")

    assert_equal "spec", source.name
    assert_equal "bin x", source.inner
    assert_equal source, M::NamedSource.new("spec", "bin x")
    assert_equal 'NamedSource { name: "spec", source: "bin x" }', source.debug
  end

  def test_report_is_error
    assert_same M::Error, M::Report
  end
end
