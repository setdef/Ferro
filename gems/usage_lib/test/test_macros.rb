# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage's seven macros, as module functions, with
# the tests of usage-lib 7.5.0's src/macros.rs.
class TestMacros < Minitest::Test
  include UsageSuite

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.5.0 src/macros.rs

  def test_spec_flag_simple
    flag = U.spec_flag("-v", "--verbose")

    assert_equal [%w[v], %w[verbose]], [flag.short, flag.long]
  end

  def test_spec_flag_with_help
    flag = U.spec_flag("-f", "--force", help: "Force operation")

    assert_equal [%w[f], %w[force], "Force operation"], [flag.short, flag.long, flag.help]
  end

  def test_spec_flag_long_only
    flag = U.spec_flag("--all")

    assert_empty flag.short
    assert_equal %w[all], flag.long
  end

  def test_spec_flag_variadic
    flag = U.spec_flag("--file", var: true, var_min: 1, var_max: 10)

    assert_equal [true, 1, 10], [flag.var, flag.var_min, flag.var_max]
  end

  def test_spec_flag_with_arg
    flag = U.spec_flag("--output", arg: "<file>", help: "Output file")

    assert_equal ["file", "Output file"], [flag.arg.name, flag.help]
  end

  def test_spec_arg_simple
    assert_equal "file", U.spec_arg("file").name
  end

  def test_spec_arg_with_options
    arg = U.spec_arg("files", var: true, var_min: 1, help: "Input files")

    assert_equal ["files", true, 1, "Input files"], [arg.name, arg.var, arg.var_min, arg.help]
  end

  def test_spec_cmd_simple
    assert_equal "install", U.spec_cmd("install").name
  end

  def test_spec_cmd_with_options
    cmd = U.spec_cmd("install", help: "Install packages", aliases: %w[i add])

    assert_equal ["install", "Install packages", %w[i add]], [cmd.name, cmd.help, cmd.aliases]
  end

  def test_defaults_macro
    assert_equal %w[a b c], U.defaults("a", "b", "c")
  end

  def test_shorts_macro
    assert_equal %w[a b c], U.shorts("a", "b", "c")
  end

  def test_longs_macro
    assert_equal %w[verbose debug], U.longs("verbose", "debug")
  end

  def test_aliases_macro
    assert_equal %w[i inst], U.aliases("i", "inst")
  end

  # SPDX-SnippetEnd

  # What each macro's own rustdoc examples build.
  def test_every_pattern_builds_what_the_builder_calls_build
    built = U.spec_flag("-s", "--long", arg: "<arg>", help: "h", help_long: "hl", var: true, var_min: 1, var_max: 2,
      required: true, global: true, hide: true, count: true, env: "E")
    by_hand = U::SpecFlagBuilder.new.short("s").long("long").arg(U::SpecArg.from_str("<arg>")).help("h")
      .help_long("hl").var(true).var_min(1).var_max(2).required(true).global(true).hide(true).count(true)
      .env("E").build

    assert_equal by_hand.debug, built.debug
  end

  def test_spec_arg_every_key
    built = U.spec_arg("a", help: "h", help_long: "hl", var: true, var_min: 1, var_max: 2, required: true,
      hide: true, env: "E")
    by_hand = U::SpecArgBuilder.new.name("a").help("h").help_long("hl").var(true).var_min(1).var_max(2)
      .required(true).hide(true).env("E").build

    assert_equal by_hand.debug, built.debug
  end

  def test_spec_cmd_every_key
    built = U.spec_cmd("c", help: "h", help_long: "hl", hide: true, subcommand_required: true,
      subcommand_help_heading: "H", subcommand_value_name: "V", external_subcommand: true,
      aliases: %w[a], hidden_aliases: %w[b])
    by_hand = U::SpecCommandBuilder.new.name("c").help("h").help_long("hl").hide(true).subcommand_required(true)
      .subcommand_help_heading("H").subcommand_value_name("V").external_subcommand(true).aliases(%w[a])
      .hidden_aliases(%w[b]).build

    assert_equal by_hand.debug, built.debug
  end

  def test_spec_flag_arg_with_long_and_short_only_the_long_takes_it
    flag = U.spec_flag("--output", arg: "<file>")

    assert_empty flag.short
    assert_equal "file", flag.arg.name
  end

  def test_macros_answer_what_the_builders_do
    assert_instance_of U::SpecFlag, U.spec_flag("--a")
    assert_instance_of U::SpecArg, U.spec_arg("a")
    assert_instance_of U::SpecCommand, U.spec_cmd("a")
  end

  # A pattern the macro has no arm for does not compile; Ruby's own
  # argument errors say so.
  def test_spec_flag_takes_one_or_two_spellings
    error = assert_raises(ArgumentError) { U.spec_flag }
    assert_equal "wrong number of arguments (given 0, expected 1..2)", error.message

    error = assert_raises(ArgumentError) { U.spec_flag("-a", "--b", "--c") }
    assert_equal "wrong number of arguments (given 3, expected 1..2)", error.message
  end

  def test_a_key_the_macro_has_no_arm_for_is_an_unknown_keyword
    error = assert_raises(ArgumentError) { U.spec_arg("a", global: true) }
    assert_equal "unknown keyword: :global", error.message

    error = assert_raises(ArgumentError) { U.spec_cmd("a", var: true, count: true) }
    assert_equal "unknown keywords: :var, :count", error.message

    error = assert_raises(ArgumentError) { U.spec_flag("--a", aliases: %w[b]) }
    assert_equal "unknown keyword: :aliases", error.message
  end

  def test_a_wrong_type_is_ruby_s_own_error
    assert_raises(TypeError) { U.spec_flag(1) }
    assert_raises(TypeError) { U.spec_arg("a", var_min: "1") }
    assert_raises(TypeError) { U.longs(:a) }
    assert_raises(TypeError) { U.aliases(1) }
    assert_raises(TypeError) { U.spec_cmd("a", aliases: "b") }
  end

  # usage's macros take <tt>$short.chars().nth(1).expect(..)</tt> and
  # <tt>&$long[2..]</tt>, which panic on a spelling too short or cut
  # inside a character; the gem refuses each with the panic's text, which
  # a Rust test drives from the real expression.
  def test_a_short_without_a_second_character_is_refused
    error = assert_raises(ArgumentError) { U.spec_flag("-", "--verbose") }
    assert_equal "short flag must be -X format", error.message
    assert_raises(ArgumentError) { U.spec_flag("", "--verbose") }
  end

  def test_a_short_keeps_its_second_character_and_drops_the_rest
    assert_equal %w[x], U.spec_flag("-xyz", "--a").short
    assert_equal %w[é], U.spec_flag("-é", "--a").short
  end

  def test_a_long_shorter_than_two_bytes_is_refused
    error = assert_raises(ArgumentError) { U.spec_flag("-") }
    assert_equal "start byte index 2 is out of bounds for string of length 1", error.message
    error = assert_raises(ArgumentError) { U.spec_flag("") }
    assert_equal "start byte index 2 is out of bounds for string of length 0", error.message
  end

  def test_a_long_cut_inside_a_character_is_refused
    error = assert_raises(ArgumentError) { U.spec_flag("-é") }
    assert_equal "start byte index 2 is not a char boundary; it is inside 'é' (bytes 1..3 of string)", error.message
  end

  def test_a_long_drops_its_first_two_bytes_whatever_they_are
    assert_equal %w[verbose], U.spec_flag("--verbose").long
    assert_equal %w[-verbose], U.spec_flag("---verbose").long
    assert_equal %w[verbose], U.spec_flag("xxverbose").long
    assert_equal %w[-], U.spec_flag("é-").long
    assert_equal [""], U.spec_flag("--").long
  end

  def test_an_arg_that_does_not_parse_raises_what_the_parse_returns
    assert_raises(U::Error::UsageErr::InvalidInput) { U.spec_flag("--a", arg: "<a> [b]") }
  end

  def test_shorts_takes_one_character_each
    error = assert_raises(TypeError) { U.shorts("ab") }
    assert_equal '"ab" is not one character, as a char is', error.message
    assert_raises(TypeError) { U.shorts("") }
    assert_equal %w[é €], U.shorts("é", "€")
  end

  def test_defaults_takes_to_s_of_each_as_to_string_does
    assert_equal %w[a 1 2.5 b], U.defaults("a", 1, 2.5, :b)
  end

  def test_a_flag_and_its_argument_in_one_hash_is_no_flag
    error = assert_raises(ArgumentError) { U.spec_flag("--output" => "<file>") }

    assert_equal "wrong number of arguments (given 0, expected 1..2)", error.message
  end

  def test_a_nil_arg_is_no_argument
    assert_nil U.spec_flag("--a", arg: nil).arg
  end

  def test_the_rdoc_examples
    flag = U.spec_flag("--all")

    assert_empty flag.short
    assert_equal ["", "1"], U.defaults(nil, 1)
    arg = U.spec_arg("file", required: true)
    assert_equal ["file", true], [arg.name, arg.required]
    assert_raises(TypeError) { U.shorts("") }
  end

  def test_the_empty_vectors
    assert_equal [[], [], [], []], [U.defaults, U.shorts, U.longs, U.aliases]
  end

  def test_the_vectors_are_the_callers_to_change
    list = U.longs("a")
    list << "b"

    assert_equal %w[a b], list
    assert_equal %w[a], U.longs("a")
  end

  def test_the_arrays_hold_utf8_text
    assert_equal [Encoding::UTF_8], U.longs("a".encode("UTF-16LE")).map(&:encoding).uniq
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: usage-lib 7.5.0's bail_parse! macro,
  #   src/error.rs:248-262

  # A context of the caller's own, as the macro takes any expression with a
  # <tt>build_err</tt> method: it keeps what it was called with.
  class ParsingContext
    attr_reader :calls

    def initialize
      @calls = []
    end

    def build_err(message, span)
      @calls << [message, span]
      Ferro::UsageLib::Error::UsageErr::InvalidInput.new(
        message, span, Ferro::UsageLib::Miette::NamedSource.new("mine.kdl", "text")
      )
    end
  end

  Span = Struct.new(:offset, :len)

  def test_bail_parse_raises_what_the_context_builds
    context = ParsingContext.new
    error = assert_raises(U::Error::UsageErr::InvalidInput) { U.bail_parse(context, Span.new(2, 3), "bad arg at 7") }

    assert_equal [["bad arg at 7", U::Miette::SourceSpan.from([2, 3])]], context.calls
    assert_instance_of U::Miette::SourceSpan, context.calls.first.last
    assert_equal "bad arg at 7", error.to_a[0]
    assert_equal U::Miette::SourceSpan.from([2, 3]), error.to_a[1]
  end

  def test_bail_parse_takes_a_source_span_as_the_span
    context = ParsingContext.new
    assert_raises(U::Error::UsageErr::InvalidInput) { U.bail_parse(context, U::Miette::SourceSpan.from([4, 1]), "x") }

    assert_equal U::Miette::SourceSpan.from([4, 1]), context.calls.first.last
  end

  def test_bail_parse_raises_whatever_the_context_answers
    context = Object.new
    def context.build_err(_message, _span)
      ArgumentError.new("mine")
    end

    assert_equal "mine", assert_raises(ArgumentError) { U.bail_parse(context, Span.new(0, 0), "x") }.message
  end

  def test_bail_parse_refuses_what_the_macro_would_not_compile
    context = ParsingContext.new

    assert_raises(TypeError) { U.bail_parse(context, Span.new(0, 0), 7) }
    assert_raises(TypeError) { U.bail_parse(context, Span.new("0", 0), "x") }
    assert_raises(RangeError) { U.bail_parse(context, Span.new(-1, 0), "x") }
    assert_raises(NoMethodError) { U.bail_parse(Object.new, Span.new(0, 0), "x") }
    assert_raises(NoMethodError) { U.bail_parse(context, Object.new, "x") }
    assert_raises(ArgumentError) { U.bail_parse(context, Span.new(0, 0)) }
    assert_empty context.calls
  end

  def test_bail_parse_raises_a_type_error_for_what_is_not_an_exception
    context = Object.new
    def context.build_err(_message, _span)
      7
    end

    assert_raises(TypeError) { U.bail_parse(context, Span.new(0, 0), "x") }
  end

  # SPDX-SnippetEnd
end
