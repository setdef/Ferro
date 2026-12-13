# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Parsing a command line (usage-lib 7.6.0 src/parse.rs).
class TestParse < Minitest::Test
  include UsageSuite

  P = Ferro::UsageLib::Parse
  R = P::TokenRole
  V = P::ParseValue

  UE = Ferro::UsageLib::Error::UsageErr

  PROOF = File.read(File.join(UsageSuite::FIXTURES, "proof.usage.kdl"))

  private def proof
    @proof ||= spec(PROOF)
  end

  # The mistakes that parsing +words+ after "ex" finds, by a spec of +kdl+
  # under a bin.
  private def mistakes(kdl, words, env = {})
    explain(spec(%(bin "ex"\n#{kdl})), %w[ex] + words, env).errors
  end

  private def mistake(kdl, words, env = {})
    found = mistakes(kdl, words, env)

    assert_equal 1, found.size, found.map(&:message)
    found.first
  end

  private def explain(spec, words, env = {})
    U::Parser.new(spec).with_env(env).explain(words)
  end

  private def roles(parsed, index)
    parsed.tokens.find { |token| token.index == index }.roles
  end

  private def named(hash)
    hash.transform_keys(&:name)
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the Parser doc example and the explain tests of
  #   usage-lib 7.6.0, src/parse.rs:712-731 and :11670-11800

  def test_the_parser_reads_a_custom_environment
    spec = spec(%(flag "--name <name>" env="NAME"))
    output = U::Parser.new(spec).with_env({ "NAME" => "john" }).parse(["cmd"])

    assert_equal({ "name" => 'String("john")' }, named(output.flags).transform_values(&:debug))
    assert_equal [P::ValueOrigin::Env.new("NAME")], output.flag_origins.values.first
  end

  def test_an_attached_long_value_is_recorded_on_the_flag_token
    spec = spec(%(name "ex"\nbin "ex"\nflag "--env <env>"\n))
    parsed = explain(spec, %w[ex --env=prod])

    assert_equal [R::Program], roles(parsed, 0)
    flag, value = roles(parsed, 1)

    assert_equal ["env", "--env", false], [flag.flag.name, flag.spelling, flag.negated]
    assert_equal [["prod"], true], [value.values, value.attached]
    assert_empty parsed.flag_origins
  end

  def test_a_detached_long_value_is_recorded_on_its_own_token
    spec = spec(%(name "ex"\nbin "ex"\nflag "--env <env>"\n))
    parsed = explain(spec, %w[ex --env prod])

    assert_kind_of R::Flag, roles(parsed, 1).first
    assert_equal [["prod"], false], [roles(parsed, 2).first.values, roles(parsed, 2).first.attached]
  end

  def test_a_short_bundle_is_attributed_to_the_bundle_token
    spec = spec(%(name "ex"\nbin "ex"\nflag "-a"\nflag "-b"\nflag "-j <n>"\n))
    parsed = explain(spec, %w[ex -abj8])

    assert_equal [R::Flag, R::Flag, R::Flag, R::Value], roles(parsed, 1).map(&:class)
    assert_equal ["8"], roles(parsed, 1).last.values
    assert_equal 2, parsed.tokens.size
  end

  def test_a_separator_and_the_words_after_it_are_distinguished
    spec = spec(%(name "ex"\nbin "ex"\narg "<src>"\narg "[raw]..."\n))
    parsed = explain(spec, %w[ex a -- -x])

    assert_equal ["src", ["a"]], [roles(parsed, 1).first.arg.name, roles(parsed, 1).first.values]
    assert_equal [R::Separator], roles(parsed, 2)
    assert_equal ["-x"], roles(parsed, 3).first.values
    assert parsed.double_dash_seen
  end

  def test_an_unknown_flag_says_what_took_it
    spec = spec(%(name "ex"\nbin "ex"\narg "[rest]..."\n))
    role = roles(explain(spec, %w[ex --wat]), 1).first

    assert_kind_of R::UnknownFlag, role
    assert_equal "rest", role.bound_as.name
  end

  def test_a_subcommand_word_is_not_a_positional
    spec = spec(%(name "ex"\nbin "ex"\ncmd "build" {\n    arg "<target>"\n}\n))
    parsed = explain(spec, %w[ex build a])

    assert_equal ['Command { name: "build" }'], roles(parsed, 1).map(&:debug)
    assert_equal "build", parsed.cmd.name
    assert_equal %w[ex build], parsed.cmds.map(&:name)
  end

  # SPDX-SnippetEnd

  def test_proof_reads_a_run
    output = U::Parser.new(proof).with_env({}).parse(%w[proof run test --os linux --os windows --download])

    assert_equal "run", output.cmd.name
    flags = named(output.flags)

    assert_equal 'MultiString(["linux", "windows"])', flags.fetch("os").debug
    assert_equal "Bool(true)", flags.fetch("download").debug
    assert_equal ["test"], [named(output.args).fetch("task").try_as_string]
    assert_equal "linux windows", flags.fetch("os").to_s
    assert_equal({ "usage_os" => "linux windows", "usage_download" => "true", "usage_task" => "test", "usage_cmd" => "run" }
      .slice(*output.as_env.keys).keys.sort, output.as_env.keys.sort & %w[usage_os usage_download usage_task usage_cmd])
  end

  def test_proof_refuses_an_unknown_flag_with_the_word
    error = assert_raises(U::Miette::Error) { U::Parser.new(proof).with_env({}).parse(%w[proof run --jsn]) }
    flag = error.downcast_ref(U::Error::UsageErr::InvalidFlag)

    assert_equal "--jsn", flag.token
    assert_same flag, error.downcast_ref(U::Error::UsageErr)
    assert_nil error.downcast_ref(U::Miette::MietteError)
    assert_includes error.debug, "--jsn"
  end

  def test_explain_lists_each_mistake_apart
    output = U::Parser.new(proof).with_env({}).explain(%w[proof watch])

    assert_equal [U::Error::UsageErr::MissingArg], output.errors.map(&:class)
    assert_equal ["run"], output.errors.first.deconstruct
    folded = assert_raises(U::Miette::Error) { U::Parser.new(proof).with_env({}).parse(%w[proof watch]) }

    assert_equal "Missing required arg: <run>", folded.message
    assert_kind_of U::Miette::MietteError, folded.downcast_ref(U::Miette::MietteError)
  end

  # Each mistake a parse makes reaches Ruby as its own class, with the
  # fields usage's variant holds (src/error.rs:21-166), from usage itself.
  def test_each_kind_of_mistake_a_parse_makes_is_its_own_class_with_its_fields
    duplicate = mistake(%(args_override_self #false\nflag "--verbose"), %w[--verbose --verbose])

    assert_instance_of UE::DuplicateFlag, duplicate
    assert_equal ["verbose"], duplicate.deconstruct
    group = mistake(%(flag "--a"\nflag "--b"\ngroup "g" "--a" "--b" required=#true), [])

    assert_instance_of UE::MissingGroup, group
    assert_equal ["g", "--a, --b"], [group.group, group.members]
    subcommand = mistake(%(subcommand_required #true\ncmd "x"\ncmd "y"), [])

    assert_instance_of UE::MissingSubcommand, subcommand
    assert_equal ["ex", "x, y"], subcommand.deconstruct
    double_dash = mistake(%(arg "<a>" double_dash="required"), %w[1])

    assert_instance_of UE::ArgRequiresDoubleDash, double_dash
    assert_equal ["a"], double_dash.deconstruct
    few = mistake(%(arg "<a>..." var_min=2), %w[1])

    assert_instance_of UE::VarArgTooFew, few
    assert_equal ["a", 2, 1], [few.name, few.min, few.got]
    few_flag = mistake(%(flag "--f <v>" var=#true var_min=2), %w[--f 1])

    assert_instance_of UE::VarFlagTooFew, few_flag
    assert_equal ["f", 2, 1], [few_flag.name, few_flag.min, few_flag.got]
    many_flag = mistake(%(flag "--f <v>" var=#true var_max=1), %w[--f 1 --f 2])

    assert_instance_of UE::VarFlagTooMany, many_flag
    assert_equal ["f", 1, 2], [many_flag.name, many_flag.max, many_flag.got]
    unknown = mistake(%(unknown_env prefix="EX_"), [], { "EX_ZZ" => "1", "EX_YY" => "2" })

    assert_instance_of UE::UnknownEnv, unknown
    assert_equal ["EX_", %w[EX_YY EX_ZZ]], [unknown.prefix, unknown.names]
    clauses = mistakes(%(clause "steps" separator=":::" {\n arg "<a>"\n arg "<b>"\n}), %w[1 ::: 2])

    assert_equal [UE::MissingClauseArg] * 2, clauses.map(&:class)
    assert_equal [["steps", 1, "b"], ["steps", 2, "b"]], clauses.map { |error| [error.clause, error.instance, error.arg] }
  end

  def test_a_mount_that_cannot_run_is_a_mistake_of_its_own_kind
    spec = spec(%(bin "ex"\ncmd "m" { mount run="exit 3" }))
    error = assert_raises(U::Miette::Error) { U::Parser.new(spec).with_env({}).parse(%w[ex m x]) }

    assert_match(/exited with code 3/, error.downcast_ref(UE::ShellError).message)
    injected = assert_raises(U::Miette::Error) { U::Parser.new(spec).with_env({}).with_mount_outputs({}).parse(%w[ex m x]) }

    assert_pattern { injected.downcast_ref(UE) => UE::MissingMountOutput["exit 3"] }
  end

  def test_a_value_given_to_a_flag_that_takes_none_shows_in_its_token
    output = U::Parser.new(proof).with_env({}).explain(%w[proof status --json=1])
    token = output.tokens.find { |each| each.word == "--json=1" }

    refute_nil token
    # usage binds the word to the flag by its spelling alone and drops the
    # "1", so only the word itself says a value was typed, and where.
    assert_equal ["--json"], token.roles.grep(R::Flag).map(&:spelling), token.debug
    assert_empty token.roles.grep(R::Value), token.debug
    assert_equal 2, token.index
    assert_empty output.errors
  end

  # usage-lib 7.6.0 ignores the text after "=" for a flag that takes no value
  # and lacks bool_value (src/parse.rs:2265-2310), so the gem binds "--help=1"
  # as it does "--help" (setdef/Ferro#297).
  def test_a_value_attached_to_a_flag_that_takes_none_is_dropped
    spec = spec(%(bin "ex"\nflag "--help"\nflag "--version"\n))

    [%w[--help=1 help], %w[--version=x version]].each do |word, name|
      output = U::Parser.new(spec).with_env({}).parse(%w[ex] + [word])

      assert_equal({ name => "Bool(true)" }, named(output.flags).transform_values(&:debug))
    end
  end

  # usage-lib 7.6.0 words the conflict of an argument as one of a flag, and
  # pushes it once per entry of the argument's conflicts
  # (src/parse.rs:3326-3334; setdef/Ferro#298).
  def test_an_arguments_conflict_is_worded_as_a_flags_and_repeats_with_its_selector
    once = %(cmd "list" {\n flag "--help"\n arg "[FILE]..." conflicts="--help"\n})
    twice = %(cmd "list" {\n flag "--help"\n arg "[FILE]..." { conflicts "--help" "--help" }\n})
    words = %w[list a.kdl --help]

    assert_equal ["Invalid flag `FILE`: conflicts with --help"], mistakes(once, words).map(&:message)
    assert_equal ["Invalid flag `FILE`: conflicts with --help"] * 2, mistakes(twice, words).map(&:message)
  end

  # usage answers --help with the page only with cli-help, and with the
  # word "help" without it (src/parse.rs:4681-4730).
  def test_help_raises_its_page
    error = assert_raises(U::Miette::Error) { U::Parser.new(proof).with_env({}).parse(%w[proof --help]) }

    if U::FEATURES.include?("cli-help")
      assert_includes error.message, "Proof sends your project"
    else
      assert_equal "help", error.message
    end
    assert_kind_of U::Error::UsageErr::Help, U::Parser.new(proof).with_env({}).explain(%w[proof --help]).errors.first
  end

  def test_explain_refused_gives_back_the_tokens_bound
    strict = spec(%(name "ex"\nbin "ex"\nunknown_flags "error"\nflag "-a"\n))
    refused = assert_raises(P::Refused) { U::Parser.new(strict).with_env({}).explain_refused(%w[ex -a --wat]) }

    assert_equal %w[ex -a --wat], refused.tokens.map(&:word)
    output = U::Parser.new(strict).with_env({}).explain_refused(%w[ex -a])

    assert_kind_of P::ParseOutput, output
  end

  def test_a_parser_works_once_and_cannot_be_copied
    parser = U::Parser.new(proof).with_env({})
    parser.parse(%w[proof status])

    assert_raises(IOError) { parser.parse(%w[proof status]) }
    assert_raises(IOError) { parser.with_env({}) }
    assert_raises(TypeError) { U::Parser.new(proof).dup }
    [{}, { freeze: true }, { freeze: false }].each do |options|
      assert_raises(TypeError) { U::Parser.new(proof).clone(**options) }
      assert_raises(TypeError) { U::Parser.new(proof).freeze.clone(**options) }
    end
    assert_raises(TypeError) { U::Parser.new("spec") }
  end

  def test_a_frozen_parser_parses_without_being_used_up
    parser = U::Parser.new(proof).with_env({}).freeze

    2.times do
      assert_equal "status", parser.parse(%w[proof status]).cmd.name
      assert_equal "status", parser.explain(%w[proof status]).cmd.name
      assert_equal "status", parser.explain_refused(%w[proof status]).cmd.name
    end
  end

  def test_a_frozen_parser_keeps_its_options_and_refuses_to_change_them
    parser = U::Parser.new(spec(%(bin "ex"\nflag "--name <name>" env="EX_NAME"\n))).with_env({ "EX_NAME" => "fromenv" }).freeze

    assert_equal "fromenv", parser.parse(%w[ex]).flags.values.first.to_s
    assert_raises(FrozenError) { parser.with_env({}) }
    assert_raises(FrozenError) { parser.with_mount_outputs({}) }
    assert_raises(FrozenError) { parser.without_running_commands }
    assert_equal "fromenv", parser.parse(%w[ex]).flags.values.first.to_s
  end

  def test_a_frozen_parser_still_refuses_what_a_parse_refuses
    parser = U::Parser.new(proof).with_env({}).freeze

    assert_raises(P::Refused) { U::Parser.new(spec(%(bin "ex"\nunknown_flags "error"\n))).with_env({}).freeze.explain_refused(%w[ex --wat]) }
    assert_raises(U::Miette::Error) { parser.parse(%w[proof --wat]) }
    assert_equal "status", parser.parse(%w[proof status]).cmd.name
  end

  def test_a_parser_used_before_it_was_frozen_stays_used_up
    parser = U::Parser.new(proof).with_env({})
    parser.parse(%w[proof status])
    parser.freeze

    assert_raises(IOError) { parser.parse(%w[proof status]) }
  end

  def test_a_frozen_parser_parses_in_each_ractor_and_here
    result = run_ractor_script(<<~RUBY)
      usage = Ferro::UsageLib
      parser = Ractor.make_shareable(usage::Parser.new(usage::Spec.from_str(#{PROOF.dump})).with_env({}))
      names = 2.times.map { Ractor.new(parser) { |shared| shared.parse(%w[proof status]).cmd.name } }.map(&:value)
      [names, parser.parse(%w[proof status]).cmd.name, Ractor.shareable?(parser)]
    RUBY

    assert_equal [%w[status status], "status", true], result
  end

  # usage's Parser is Send and not Clone, so no copy exists to send. Ruby 4.0
  # copies a plain object with clone, which raises the TypeError of
  # initialize_copy. Ruby 4.1 copies one field by field, so a Parser holds a
  # Native::NoClone, a typed data object with no Marshal hook, which Ruby 4.1
  # refuses. A frozen Parser is shareable, and another Ractor gets the object
  # itself.
  def test_a_parser_is_refused_to_another_ractor_unless_it_is_frozen
    refused, shareable, shared = run_ractor_script(<<~RUBY)
      spec = Ferro::UsageLib::Spec.from_str(%(bin "ex")).freeze
      refused = begin
        Ractor.new(Ferro::UsageLib::Parser.new(spec)) { |copy| copy.class.name }.value
      rescue TypeError, Ractor::Error => e
        [e.class.name, e.message]
      end
      frozen = Ferro::UsageLib::Parser.new(spec).freeze
      [refused, Ractor.shareable?(frozen), Ractor.new(frozen) { |parser| parser.frozen? }.value]
    RUBY

    assert_kind_of Array, refused, "a parser crossed to another Ractor"
    if RUBY_VERSION >= "4.1"
      assert_equal "Ractor::Error", refused.first
      assert_match(/\Acan not copy (a )?Ferro::UsageLib::/, refused.last)
    else
      assert_equal ["TypeError", "can't copy Ferro::UsageLib::Parse::Parser"], refused
    end
    assert shareable
    assert shared
  end

  def test_the_output_hands_out_the_parses_own_flags
    output = U::Parser.new(proof).with_env({}).parse(%w[proof status --json])
    flag = output.flags.keys.first

    refute output.is_mounted_flag(flag)
    assert_equal flag, output.cmd.flags.find { |each| each.name == "json" }
    refute_predicate output, :frozen?
    assert Ractor.shareable?(output.freeze)
    assert output.debug.start_with?("ParseOutput {"), output.debug
    assert_raises(TypeError) { output.dup }
  end

  def test_an_output_is_the_callers_to_change
    output = U::Parser.new(proof).with_env({}).parse(%w[proof status --json])
    flag = output.flags.keys.first
    assert_raises(FrozenError) { output.flags[flag] = V::Bool.new(false) }
    output.flags = { flag => V::Bool.new(false) }
    output.double_dash_seen = true
    output.external = %w[tool --x]
    output.warnings = [U::Warning.flag("--old", "gone", nil, nil)]

    assert_equal ["Bool(false)"], output.flags.values.map(&:debug)
    refute output.is_mounted_flag(output.flags.keys.first)
    assert output.double_dash_seen
    assert_equal %w[tool --x], output.external
    assert_equal ["gone"], output.warnings.map(&:message)
  end

  def test_an_output_takes_its_errors_and_origins_back
    output = U::Parser.new(proof).with_env({}).explain(%w[proof watch])
    output.errors = [U::Error::UsageErr::MissingArg.new("run")]
    flag = output.cmd.flags.first
    output.flag_origins = { flag => [P::ValueOrigin::Default, P::ValueOrigin::Env.new("X")] }

    assert_equal ["Missing required arg: <run>"], output.errors.map(&:message)
    assert_equal [P::ValueOrigin::Default, P::ValueOrigin::Env.new("X")], output.flag_origins.values.first
    assert_raises(TypeError) { output.errors = [RuntimeError.new("x")] }
    assert_raises(TypeError) { output.flags = { flag => true } }
  end

  def test_a_token_binding_copies_and_changes_as_a_value
    output = U::Parser.new(proof).with_env({}).explain(%w[proof status])
    token = output.tokens.last.dup
    token.word = "changed"
    token.roles = [R::Command.new("other"), R::Program]
    output.tokens = [token]

    assert_equal "changed", output.tokens.first.word
    assert_equal ['Command { name: "other" }', "Program"], output.tokens.first.roles.map(&:debug)
    assert_raises(NoMethodError) { P::TokenBinding.new }
  end

  def test_free_functions
    assert_equal "status", U.parse(proof, %w[proof status]).cmd.name
    assert_equal "ls", P.multicall_basename("/usr/bin/ls.exe")
    assert_equal "ls", P.multicall_applet("/usr/bin/ls", "box", "box")
    assert_nil P.multicall_applet("box", "box", nil)
    assert_includes U.available_flags([proof.cmd]).map(&:name), "quiet"
    assert_equal "status", P.parse_partial(proof, %w[proof status]).cmd.name
    assert_equal "status", P.parse_partial_for_completion(proof, %w[proof status]).cmd.name
  end

  def test_parse_values
    assert_equal true, V::Bool.new(true).try_as_bool
    assert_nil V::Bool.new(true).try_as_string
    assert_equal %w[a b], V::MultiString.new(%w[a b]).try_as_multi_string_ref
    assert_equal [true, false], V::MultiBool.new([true, false]).try_as_multi_bool
    assert_equal "true false", V::MultiBool.new([true, false]).to_s
    assert_equal "'a b' c", V::MultiString.new(["a b", "c"]).to_s
    assert_equal 'String("x")', V::String.new("x").debug
    assert_raises(TypeError) { V::Bool.new("yes") }
    assert_pattern { V::String.new("x") => V::String["x"] }
  end

  def test_value_origins_and_token_roles_debug_as_rust
    assert_equal "DefaultMissing", P::ValueOrigin::DefaultMissing.debug
    assert_equal 'Env("A")', P::ValueOrigin::Env.new("A").debug
    assert_equal 'DefaultIf { selector: "s", when: None }', P::ValueOrigin::DefaultIf.new("s", nil).debug
    assert_equal "Program", R::Program.debug
    assert_equal 'Command { name: "run" }', R::Command.new("run").debug
  end

  # The other enums of usage's with variants that have named fields answer
  # them by usage's names (src/parse.rs:282-340; docs/contributors/design/
  # translation.md, "a variant's fields with names").
  def test_value_origins_and_token_roles_answer_their_fields_by_name
    assert_equal({ selector: "s", when: nil }, P::ValueOrigin::DefaultIf.new("s", nil).deconstruct_keys(nil))
    assert_equal({ name: "run" }, R::Command.new("run").deconstruct_keys(nil))
    assert_equal({ flag: "f", spelling: "-f", negated: false }, R::Flag.new("f", "-f", false).deconstruct_keys(nil))
    assert_equal({ flag: "f", values: ["v"], attached: true }, R::Value.new("f", ["v"], true).deconstruct_keys(nil))
    assert_equal({ arg: "a", values: ["v"] }, R::Arg.new("a", ["v"]).deconstruct_keys(nil))
    assert_equal({ spelling: "-h" }, R::Builtin.new("-h").deconstruct_keys(nil))
    assert_equal({ ends: ";" }, R::ValueTerminator.new(";").deconstruct_keys(nil))
    assert_equal({ bound_as: nil }, R::UnknownFlag.new(nil).deconstruct_keys(nil))
    assert_equal({ reason: "no" }, R::Refused.new("no").deconstruct_keys(nil))
    assert_equal({ arg: "a", sigil: "@", values: ["v"] }, R::Sigil.new("a", "@", ["v"]).deconstruct_keys(nil))
    assert_equal({ name: "c" }, R::ClauseSeparator.new("c").deconstruct_keys(nil))
    assert_pattern { R::Flag.new("f", "-f", false) => R::Flag(flag: "f", negated: false) }
    assert_pattern { P::ValueOrigin::DefaultIf.new("s", nil) => P::ValueOrigin::DefaultIf(selector: "s", when: nil) }
  end

  # ValueOrigin and TokenRole are `#[non_exhaustive]` (src/parse.rs:282-284,
  # :315-317), so a later usage can add a variant the gem does not bind. The
  # native layer builds the class named here for it, as `UsageErr`'s falls
  # back to its base class (ext/ferro_usage_lib/src/parse.rs, `unrecognized`),
  # and no usage-lib 7.6.0 value reaches it.
  def test_a_variant_a_later_usage_adds_is_a_value_of_the_enums_module
    [P::ValueOrigin, P::TokenRole].each do |enum|
      later = enum.const_get(:Unrecognized).new("Later { x: 1 }")

      assert_kind_of enum, later
      assert_equal "Later { x: 1 }", later.debug
      assert_equal "Later", later.name
      assert_equal enum.const_get(:Unrecognized).new("Later { x: 1 }"), later
      assert_equal enum.const_get(:Unrecognized).new("Later { x: 1 }").hash, later.hash
      refute_equal enum.const_get(:Unrecognized).new("Later { x: 2 }"), later
      assert_predicate later, :frozen?
      assert_same later, later.dup
    end
  end

  def test_warnings
    spec = spec(%(name "ex"\nbin "ex"\nflag "--old" deprecated="use --new"\n))
    warning = U::Parser.new(spec).with_env({}).parse(%w[ex --old]).warnings.first

    assert_same U::WarningKind::DeprecatedFlag, warning.kind
    assert_equal "--old", warning.name
    assert_equal "warning: --old is deprecated: use --new\n", warning.render
    assert_equal warning.render, U::Warn.render([warning])
    assert_equal "warning: --old is deprecated, removed at 2.0\n", U::Warning.flag("--old", nil, nil, "2.0").render
    assert_same U::WarningKind::Other, U::WarningKind.default
    assert_equal(-1, U::Warn.compare("1.2", "1.10"))
    assert_nil U::Warn.compare("x", "1")
    refute U::Warn.version_reaches("1.0", "2.0")
    later = U::Warning.flag("--x", nil, "9.0", nil)

    reached = U::Warning.flag("--y", nil, "1.0", nil)
    warnings = [later, reached]

    assert_nil U::Warn.retain_reached(warnings, "1.0")
    assert_equal [reached], warnings
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: usage-lib 7.6.0 src/spec/cmd.rs:1184-1185 expects a
  #   mount command to be valid shell syntax, once a global flag precedes it

  def test_a_mount_that_is_not_shell_words_raises_argument_error
    spec = spec(<<~KDL)
      bin "ex"
      flag "--g" global=#true
      cmd "m" { mount run="echo 'unterminated" }
    KDL
    %i[parse explain explain_refused].each do |method|
      error = assert_raises(ArgumentError) { U::Parser.new(spec).with_env({}).public_send(method, %w[ex --g m]) }

      assert_equal "mount command should be valid shell syntax: ParseError", error.message
    end
    # The same spec reads and parses again: nothing is left poisoned.
    assert_equal "status", U::Parser.new(proof).with_env({}).parse(%w[proof status]).cmd.name
  end

  # SPDX-SnippetEnd

  def test_a_parse_runs_in_another_ractor
    result = run_ractor_script(<<~RUBY)
      ractor = Ractor.new(#{PROOF.dump}) do |kdl|
        usage = Ferro::UsageLib
        output = usage::Parser.new(usage::Spec.from_str(kdl)).with_env({}).parse(%w[proof status --json])
        [output.cmd.name, output.flags.keys.map(&:name)]
      end
      ractor.value
    RUBY

    assert_equal ["status", ["json"]], result
  end

  # A parse runs a choices command to check a value, so every entry point
  # that reaches usage's parse runs it without the GVL
  # (UsageSuite#releases_during).
  def test_a_parse_releases_the_gvl_while_a_command_runs
    spec = spec(%(arg "<x>" { choices run="echo a" }\n))
    output = assert_released("parse") { U::Parser.new(spec).with_env({}).parse(%w[cmd a]) }

    assert_equal "a", output.args.values.first.try_as_string
    assert_released("explain") { U::Parser.new(spec).with_env({}).explain(%w[cmd a]) }
    assert_released("explain_refused") { U::Parser.new(spec).with_env({}).explain_refused(%w[cmd a]) }
    assert_released("Parse.parse") { U.parse(spec, %w[cmd a]) }
    assert_released("parse_partial") { P.parse_partial(spec, %w[cmd a]) }
    assert_released("parse_partial_for_completion") { P.parse_partial_for_completion(spec, %w[cmd a]) }
  end
end
