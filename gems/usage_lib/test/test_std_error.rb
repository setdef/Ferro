# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# std's `Error` on usage-lib 7.6.0's four public error types: `UsageErr` and
# `EnumParseError`, which thiserror derives (src/error.rs:5-18), and the
# `miette` module's `MietteError` and `Error` (src/miette.rs:119, :166).
# thiserror writes only `source`, so `description` is std's text and `cause`
# is `source()`; the only variant with a source is `UsageErr::Miette`, whose
# `#[from]` field is one. The translation table's row for std's `Error`
# gives each a counterpart.
class TestStdError < Minitest::Test
  include UsageSuite

  E = Ferro::UsageLib::Error
  M = Ferro::UsageLib::Miette

  DESCRIPTION = "description() is deprecated; use Display"

  # One error of each variant of UsageErr, built as Rust code builds one.
  private def usage_errs
    span = M::SourceSpan.from([0, 5])
    named = M::NamedSource.new("spec.kdl", "name x")
    kdl = assert_raises(E::UsageErr::KdlError) { U::Spec.from_str(%(bin "deploy"\nflag "-v --verbose" {)) }
    {
      InvalidFlag: E::UsageErr::InvalidFlag.new(token: "--jsn", reason: "unknown", span:, input: "--jsn"),
      MissingFlag: E::UsageErr::MissingFlag.new("name"),
      DuplicateFlag: E::UsageErr::DuplicateFlag.new("name"),
      MissingGroup: E::UsageErr::MissingGroup.new(group: "g", members: "a, b"),
      InvalidInput: E::UsageErr::InvalidInput.new("bad", span, named),
      InvalidSpec: E::UsageErr::InvalidSpec.new("bad"),
      MissingArg: E::UsageErr::MissingArg.new("name"),
      MissingClauseArg: E::UsageErr::MissingClauseArg.new(clause: "c", instance: 1, arg: "a"),
      MissingSubcommand: E::UsageErr::MissingSubcommand.new("run", "a, b"),
      ArgRequiresDoubleDash: E::UsageErr::ArgRequiresDoubleDash.new("name"),
      Help: E::UsageErr::Help.new("help"),
      Version: E::UsageErr::Version.new("1.0"),
      Miette: E::UsageErr::Miette.new(M::MietteError.new("folded")),
      IO: E::UsageErr::IO.new(Errno::ENOENT.new),
      Strum: E::UsageErr::Strum.new(E::EnumParseError.new("maybe")),
      FromUtf8Error: E::UsageErr::FromUtf8Error.new("\xFF".b),
      KdlError: kdl,
      FileError: E::UsageErr::FileError.new(Errno::ENOENT.new, "spec.kdl"),
      ShellError: E::UsageErr::ShellError.new("failed"),
      VarArgTooFew: E::UsageErr::VarArgTooFew.new(name: "n", min: 1, got: 0),
      VarArgTooMany: E::UsageErr::VarArgTooMany.new(name: "n", max: 1, got: 2),
      VarFlagTooFew: E::UsageErr::VarFlagTooFew.new(name: "n", min: 1, got: 0),
      VarFlagTooMany: E::UsageErr::VarFlagTooMany.new(name: "n", max: 1, got: 2),
      InvalidPath: E::UsageErr::InvalidPath.new("p"),
      InvalidView: E::UsageErr::InvalidView.new("v"),
      InvalidOutput: E::UsageErr::InvalidOutput.new("o"),
      InvalidValue: E::UsageErr::InvalidValue.new(name: "n", value: "v", reason: "r"),
      UnsupportedShell: E::UsageErr::UnsupportedShell.new("csh"),
      MissingMountOutput: E::UsageErr::MissingMountOutput.new("mount"),
      UnknownEnv: E::UsageErr::UnknownEnv.new(prefix: "P_", names: ["P_A"]),
    }
  end

  private def every_error
    usage_errs.transform_keys { |name| "UsageErr::#{name}" }.merge(
      "EnumParseError" => E::EnumParseError.new("maybe"),
      "MietteError" => M::MietteError.new("folded"),
    )
  end

  # Asserts that the block warns, as a deprecated method does when Ruby's
  # deprecation warnings are on, and says nothing when they are off, and
  # answers the block's value.
  private def assert_deprecated(pattern)
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    value = nil
    assert_output(nil, pattern) { value = yield }
    Warning[:deprecated] = false
    assert_silent { yield }
    value
  ensure
    Warning[:deprecated] = deprecated
  end

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  # A TeraError holds an error of the tera crate, which Ruby cannot make, so
  # one exists only where the native layer raised it.
  def test_the_variants_tested_are_every_variant_of_usage_err_that_ruby_can_make
    assert_equal (E::UsageErr.constants(false) - [:TeraError]).sort, usage_errs.keys.sort
  end

  # The native layer cannot ask a value it cannot rebuild, so a TeraError
  # keeps what std's `Error` answered when usage-lib raised it, as it keeps
  # what miette's `Diagnostic` answered.
  #
  # Only the Markdown renderer raises a TeraError; Rust tests check the other
  # builds.
  if U::FEATURES.include?("markdown")
    def test_a_raised_tera_error_answers_what_std_answered_when_it_was_raised
      error = assert_raises(E::UsageErr::TeraError) do
        U::Docs::Markdown::MarkdownRenderer.new(U::Spec.from_str(%(bin "ex"\n))).with_template(U::Docs::Markdown::MarkdownTemplate::Spec, "{{").render_spec
      end

      assert_equal DESCRIPTION, quietly { error.description }
      assert_nil error.source
    end
  end

  def test_description_answers_the_text_std_gives_where_an_impl_keeps_the_default
    every_error.each do |name, error|
      pattern = /warning: #{Regexp.escape(error.class.name)}#description is deprecated: use the Display impl or to_string\(\)/
      description = assert_deprecated(pattern) { error.description }

      assert_equal DESCRIPTION, description, name
      refute_equal error.message, description, name
    end
  end

  def test_description_answers_a_new_string_that_is_the_callers_own
    error = E::EnumParseError.new("maybe")
    first = quietly { error.description }

    refute_same first, quietly { error.description }
    refute_predicate first, :frozen?
  end

  def test_description_works_on_a_frozen_error
    assert_equal DESCRIPTION, quietly { E::UsageErr::MissingFlag.new("name").freeze.description }
  end

  def test_source_answers_nil_where_the_impl_has_none
    every_error.each do |name, error|
      next if name == "UsageErr::Miette"

      assert_nil error.source, name
    end
  end

  # thiserror's `#[from]` on `Miette(MietteError)` makes the field the source.
  def test_the_miette_variant_answers_its_miette_error_as_its_source
    inner = M::MietteError.new("folded")
    source = E::UsageErr::Miette.new(inner).source

    assert_instance_of M::MietteError, source
    assert_equal "folded", source.message
    assert_equal inner, source
  end

  def test_source_is_no_deprecated_method
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    assert_silent { every_error.each_value(&:source) }
  ensure
    Warning[:deprecated] = deprecated
  end

  # On an exception class Rust's `cause` is Ruby's own `Exception#cause`,
  # which the gem does not override.
  def test_cause_is_rubys_own
    every_error.each_value { |error| assert_equal Exception, error.method(:cause).owner }
  end

  def test_cause_is_the_error_being_handled
    handled = IOError.new("the first")
    error = begin
      begin
        raise handled
      rescue IOError
        raise E::UsageErr::MissingFlag, "name"
      end
    rescue E::UsageErr => raised
      raised
    end

    assert_same handled, error.cause
  end

  class SubError < E::UsageErr::MissingFlag
  end

  def test_a_subclass_is_warned_by_its_own_name_and_answers_its_variants_text
    assert_deprecated(/warning: TestStdError::SubError#description is deprecated/) do
      assert_equal DESCRIPTION, SubError.new("name").description
    end
  end

  # `miette::Error` answers the `source` of the error it boxes
  # (src/miette.rs:166-170).
  def test_a_miette_error_answers_what_the_error_it_boxes_does
    miette = M::Error.new(E::UsageErr::Miette.new(M::MietteError.new("folded")))

    assert_equal "folded", miette.source.message
    assert_instance_of M::MietteError, miette.source
    assert_nil M::Error.msg("bad spec").source
    assert_nil M::Error.new(E::UsageErr::MissingFlag.new("name")).source
    pattern = /warning: Ferro::UsageLib::Miette::Error#description is deprecated: use the Display impl or to_string\(\)/

    assert_equal DESCRIPTION, assert_deprecated(pattern) { miette.description }
    assert_equal DESCRIPTION, quietly { M::Error.msg("bad spec").description }
  end

  # For an error that is none of usage's, Ruby's counterpart of the source
  # chain is `cause`, as `debug` lists the chain.
  def test_a_miette_error_around_another_exception_answers_its_cause
    cause = IOError.new("the first")
    error = begin
      begin
        raise cause
      rescue IOError
        raise ArgumentError, "the second"
      end
    rescue ArgumentError => raised
      raised
    end
    miette = M::Error.new(error)

    assert_same cause, miette.source
    assert_nil M::Error.new(ArgumentError.new("no cause")).source
    assert_equal DESCRIPTION, quietly { miette.description }
  end

  def test_a_miette_error_around_a_kdl_error_answers_as_the_kdl_error_does
    kdl = usage_errs.fetch(:KdlError)
    miette = M::Error.new(kdl)

    assert_nil miette.source
    assert_equal DESCRIPTION, quietly { miette.description }
  end

  def test_a_miette_error_is_an_exception_whose_cause_is_rubys
    assert_equal Exception, M::Error.instance_method(:cause).owner
  end
end
