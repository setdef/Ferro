# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "timeout"

# Building a Miette::Error (usage-lib 7.5.0 src/miette.rs:121-176).
class TestMiette < Minitest::Test
  include UsageSuite

  M = Ferro::UsageLib::Miette

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.5.0's miette module,
  #   src/miette.rs:414-435

  def test_reports_include_error_source_chains
    outer = begin
      begin
        raise M::MietteError, "root cause"
      rescue M::MietteError
        raise "outer failure"
      end
    rescue RuntimeError => e
      e
    end

    assert_includes M::Error.new(outer).debug, "outer failure\n\nCaused by:\n  1: root cause"
  end

  def test_a_chain_of_causes_that_loops_ends_where_it_comes_back
    first = RuntimeError.new("first")
    second = RuntimeError.new("second")
    first.define_singleton_method(:cause) { second }
    second.define_singleton_method(:cause) { first }

    debug = Timeout.timeout(2) { M::Error.new(first).debug }

    assert_equal "first\n\nCaused by:\n  1: second", debug
  end

  def test_plain_errors_keep_their_underlying_message
    error = U::Error::UsageErr::Miette.new(M::MietteError.new("specific detail"))

    assert_equal "Invalid usage config: specific detail", error.message
  end

  # SPDX-SnippetEnd

  def test_new_wraps_any_exception
    inner = ArgumentError.new("bad input")
    error = M::Error.new(inner)

    assert_equal "bad input", error.message
    assert_same inner, error.downcast_ref(ArgumentError)
    assert_same inner, error.downcast_ref(StandardError)
    assert_nil error.downcast_ref(U::Error::UsageErr)
    assert_equal "bad input", error.debug
    assert_raises(TypeError) { M::Error.new("not an exception") }
  end

  def test_new_of_a_usage_error_renders_its_diagnostic
    flag = U::Error::UsageErr::InvalidFlag.new(token: "--jsn", reason: "no such flag", span: M::SourceSpan.from([5, 5]),
      input: "ex a --jsn")
    error = M::Error.new(flag)

    assert_equal "Invalid flag `--jsn`: no such flag", error.message
    assert_same flag, error.downcast_ref(U::Error::UsageErr::InvalidFlag)
    assert_includes error.debug, "ex a --jsn"
    refute_equal flag.debug, error.debug
  end

  def test_the_diagnostic_of_a_parse_matches_one_built_from_its_error
    proof = spec(File.read(File.join(FIXTURES, "proof.usage.kdl")))
    raised = assert_raises(M::Error) { U::Parser.new(proof).with_env({}).parse(%w[proof run --jsn]) }
    inner = raised.downcast_ref(U::Error::UsageErr)

    assert_equal raised.debug, M::Error.from(inner).debug
    assert_equal raised.message, M::Error.new(inner).message
  end

  def test_a_shell_error_names_its_code
    error = M::Error.from(U::Error::UsageErr::ShellError.new("exited with code 1"))

    assert_equal "  usage::shell\n\nexited with code 1", error.debug
  end

  def test_msg_wraps_a_message
    error = M::Error.msg("plain")

    assert_equal "plain", error.message
    assert_equal "plain", error.debug
    assert_instance_of M::MietteError, error.downcast_ref(M::MietteError)
    assert_equal "plain", error.downcast_ref(M::MietteError).message
    assert_raises(TypeError) { M::Error.msg(7) }
  end

  def test_from_takes_a_usage_error_only
    assert_raises(TypeError) { M::Error.from(ArgumentError.new("x")) }
    assert_raises(TypeError) { M::Error.from(M::MietteError.new("x")) }
  end

  def test_a_usage_error_with_no_rust_value_has_no_diagnostic
    kdl = assert_raises(U::Error::UsageErr::KdlError) { U::Spec.from_str(%(name "unterminated\n)) }
    error = M::Error.from(kdl)

    assert_equal kdl.message, error.message
    assert_raises(TypeError) { error.debug }
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: usage-lib 7.5.0's miette! and bail! macros,
  #   src/miette.rs:285-303

  def test_the_miette_macro_builds_what_it_expands_to
    error = M.miette("Missing required arg: <run>")

    assert_instance_of M::Error, error
    assert_equal "Missing required arg: <run>", error.message
    assert_equal M::Error.msg("Missing required arg: <run>").debug, error.debug
    assert_equal "Missing required arg: <run>", error.downcast_ref(M::MietteError).message
    assert_raises(TypeError) { M.miette(7) }
    assert_raises(ArgumentError) { M.miette }
  end

  def test_the_bail_macro_raises_what_miette_builds
    error = assert_raises(M::Error) { M.bail("stop at #{1 + 1}") }

    assert_equal "stop at 2", error.message
    assert_instance_of M::MietteError, error.downcast_ref(M::MietteError)
    assert_raises(TypeError) { M.bail(7) }
  end

  # SPDX-SnippetEnd

  def test_it_can_be_raised
    error = assert_raises(M::Report) { raise M::Error.msg("stop") }

    assert_equal "stop", error.message
  end
end
