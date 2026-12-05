# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage's builders (docs/contributors/design/gems/usage_lib.md, "Builders"), with
# the tests of usage-lib 7.5.0's src/spec/builder.rs.
class TestBuilder < Minitest::Test
  include UsageSuite

  F = U::SpecFlagBuilder
  A = U::SpecArgBuilder
  C = U::SpecCommandBuilder

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.5.0 src/spec/builder.rs

  def test_flag_builder_basic
    flag = F.new.name("verbose").short("v").long("verbose").help("Enable verbose output").build

    assert_equal ["verbose", ["v"], ["verbose"], "Enable verbose output"], [flag.name, flag.short, flag.long, flag.help]
  end

  def test_flag_builder_multiple_values
    flag = F.new.shorts(%w[v V]).longs(%w[verbose loud]).default_values(%w[info warn]).build

    assert_equal [%w[v V], %w[verbose loud], %w[info warn]], [flag.short, flag.long, flag.default]
    refute flag.required
  end

  def test_flag_builder_variadic
    flag = F.new.long("file").var(true).var_min(1).var_max(10).build

    assert_equal [true, 1, 10], [flag.var, flag.var_min, flag.var_max]
  end

  def test_flag_builder_conditional_requirements
    flag = F.new.long("config").requires_if("special.toml", "--key")
      .requires_ifs([["remote.toml", "--token"], ["signed.toml", "--identity"]]).build

    assert_equal [
      U::SpecRequiresIf.new("special.toml", "--key"),
      U::SpecRequiresIf.new("remote.toml", "--token"),
      U::SpecRequiresIf.new("signed.toml", "--identity"),
], flag.requires_if
  end

  def test_flag_builder_conditional_defaults
    flag = F.new.long("bin-names").default_if("--json", "true").default_if_eq("--output", "json", "pretty").build

    assert_equal [U::SpecDefaultIf.new("--json", nil, "true"), U::SpecDefaultIf.new("--output", "json", "pretty")],
      flag.default_if
  end

  def test_flag_builder_name_derivation
    assert_equal "verbose", F.new.short("v").long("verbose").build.name
    assert_equal "v", F.new.short("v").build.name
  end

  def test_arg_builder_basic
    arg = A.new.name("file").help("Input file").required(true).build

    assert_equal ["file", "Input file", true], [arg.name, arg.help, arg.required]
  end

  def test_arg_builder_variadic
    arg = A.new.name("files").var(true).var_min(1).var_max(10).help("Input files").build

    assert_equal ["files", true, 1, 10], [arg.name, arg.var, arg.var_min, arg.var_max]
  end

  def test_arg_builder_defaults
    arg = A.new.name("file").default_values(%w[a.txt b.txt]).build

    assert_equal %w[a.txt b.txt], arg.default
    refute arg.required
  end

  def test_arg_builder_drops_validation_error_without_expression
    assert_nil A.new.name("port").validate_error("must be a valid port").build.validate_error
  end

  def test_command_builder_basic
    cmd = C.new.name("install").help("Install packages").build

    assert_equal ["install", "Install packages"], [cmd.name, cmd.help]
  end

  def test_command_builder_aliases
    cmd = C.new.name("install").alias("i").aliases(%w[add get]).hidden_aliases(%w[inst]).build

    assert_equal [%w[i add get], %w[inst]], [cmd.aliases, cmd.hidden_aliases]
  end

  def test_command_builder_with_flags_and_args
    flag = F.new.short("f").long("force").build
    arg = A.new.name("package").required(true).build
    cmd = C.new.name("install").flag(flag).arg(arg).build

    assert_equal [["force"], ["package"]], [cmd.flags.map(&:name), cmd.args.map(&:name)]
  end

  def test_arg_builder_choices
    choices = A.new.name("format").choices(%w[json yaml toml]).build.choices

    assert_equal %w[json yaml toml], choices.choices
    assert_nil choices.env
  end

  def test_arg_builder_choices_run_keeps_the_declared_values
    choices = A.new.name("service").choices_run("printf 'app\\ndatabase\\n'").choices(["local"]).build.choices

    assert_equal ["local"], choices.choices
    assert_equal "printf 'app\\ndatabase\\n'", choices.run
  end

  def test_command_builder_subcommands
    cmd = C.new.name("main").subcommand(C.new.name("sub1").build).subcommand(C.new.name("sub2").build).build

    assert_equal %w[sub1 sub2], cmd.subcommands.keys
  end

  def test_command_builder_before_after_help
    cmd = C.new.name("test").before_help("Before help text").before_help_long("Before help long text")
      .after_help("After help text").after_help_long("After help long text").build

    assert_equal ["Before help text", "Before help long text", "After help text", "After help long text"],
      [cmd.before_help, cmd.before_help_long, cmd.after_help, cmd.after_help_long]
  end

  def test_command_builder_examples
    cmd = C.new.name("test").example("mycli run").example_with_help("mycli build", "Build example", "Build the project").build

    assert_equal ["mycli run", "mycli build"], cmd.examples.map(&:code)
    assert_equal ["Build example", "Build the project"], [cmd.examples[1].header, cmd.examples[1].help]
  end

  # SPDX-SnippetEnd

  def test_build_uses_the_builder_up
    builder = F.new.long("x")
    flag = builder.build

    refute_predicate flag, :frozen?
    error = assert_raises(IOError) { builder.long("y") }

    assert_equal "Ferro::UsageLib::SpecFlagBuilder consumed by build", error.message
    assert_raises(IOError) { builder.build }
  end

  def test_a_builder_copies_and_freezes_as_a_value
    builder = C.new.name("a")
    copy = builder.dup.name("b")

    assert_equal %w[a b], [builder.build.name, copy.build.name]
    assert_raises(FrozenError) { A.new.freeze.name("x") }
    assert_includes U::SpecFlag.builder.long("v").debug, "SpecFlagBuilder"
  end

  def test_a_frozen_builder_builds_without_being_used_up
    [F, A, C].each do |klass|
      builder = klass.new.name("x").freeze
      built = Array.new(2) { builder.build }

      assert_equal %w[x x], built.map(&:name)
      refute_same built.first, built.last
      refute_predicate built.first, :frozen?
      assert_predicate builder, :frozen?
      assert_equal "x", builder.dup.build.name
      assert_raises(FrozenError) { builder.name("y") }
    end
  end

  def test_a_builder_used_before_it_was_frozen_stays_used_up
    builder = F.new.long("x")
    builder.build
    builder.freeze

    assert_raises(IOError) { builder.build }
  end

  def test_a_frozen_builder_builds_in_each_ractor_at_once
    [F, A, C].each do |klass|
      name = klass.name.sub("Ferro::UsageLib::", "")
      result = run_ractor_script(<<~RUBY)
        klass = Ferro::UsageLib.const_get(#{name.dump})
        builder = Ractor.make_shareable(klass.new.name("shared"))
        ractors = 4.times.map do
          Ractor.new(builder) do |shared|
            200.times.map { [shared.build.name, shared.dup.build.name, shared.debug.include?("shared")] }.uniq
          end
        end
        ractors.map(&:value)
      RUBY

      assert_equal [[["shared", "shared", true]]] * 4, result
    end
  end

  def test_each_type_answers_its_builder
    assert_instance_of F, U::SpecFlag.builder
    assert_instance_of A, U::SpecArg.builder
    assert_instance_of C, U::SpecCommand.builder
    assert_same F, U::Spec::Builder::SpecFlagBuilder
    assert_raises(NoMethodError) { F.allocate }
  end

  def test_default_is_a_builder_with_nothing_set
    [F, A, C].each do |klass|
      assert_instance_of klass, klass.default
      refute_same klass.default, klass.default
      assert_equal klass.new.debug, klass.default.debug
    end
  end

  def test_a_builder_refuses_what_rust_would_not_compile
    assert_raises(TypeError) { F.new.short("vv") }
    assert_raises(TypeError) { F.new.global("yes") }
    assert_raises(ArgumentError) { F.new.long }
    assert_raises(TypeError) { C.new.flag(A.new.build) }
  end

  FLAG_ARGS = {
    name: ["n"],
    short: ["v"],
    shorts: [%w[v w]],
    long: ["l"],
    longs: [%w[l m]],
    default_value: ["d"],
    default_values: [%w[d e]],
    help: ["h"],
    help_long: ["hl"],
    help_md: ["hm"],
    note: ["note"],
    warning: ["warn"],
    surface: ["s"],
    available_if: ["x"],
    var: [true],
    var_min: [3],
    var_max: [4],
    required: [true],
    required_if: ["--a"],
    required_if_any: [%w[--a --b]],
    required_if_eq: %w[--a x],
    required_if_eq_all: [[%w[--a x]]],
    required_unless: ["--a"],
    required_unless_any: [%w[--a --b]],
    required_unless_all: [%w[--a --b]],
    global: [true],
    hide: [true],
    count: [true],
    allow_hyphen_values: [true],
    require_equals: [true],
    value_optional: [true],
    bool_value: [true],
    default_missing: ["m"],
    arg: [U::SpecArg.from("<a>")],
    negate: ["--no-x"],
    override_with: ["--a"],
    overrides_with: [%w[--a --b]],
    require: ["--a"],
    requires: [%w[--a --b]],
    requires_if: %w[v --a],
    requires_ifs: [[%w[v --a]]],
    default_if: %w[--a v],
    default_if_eq: %w[--a x v],
    default_ifs: [[U::SpecDefaultIf.new("--a", "x", "v")]],
    help_heading: ["H"],
    action: [U::SpecFlagAction::Version],
    env: ["E"],
    env_fallback: ["F"],
    deprecated_env: ["D"],
    deprecated: ["old"],
    deprecated_warn_at: ["1.0"],
    deprecated_remove_at: ["2.0"],
    usage: ["-x"],
    help_first_line: ["first"],
    effect: [U::SpecCommandEffect::Write],
  }.freeze

  ARG_ARGS = {
    surface: ["s"],
    available_if: ["x"],
    name: ["n"],
    sigil: ["$"],
    value_names: [%w[a b]],
    default_value: ["d"],
    default_values: [%w[d e]],
    help: ["h"],
    help_long: ["hl"],
    help_md: ["hm"],
    note: ["note"],
    warning: ["warn"],
    var: [true],
    var_min: [3],
    var_max: [4],
    required: [true],
    requires: [%w[--a --b]],
    required_if_any: [%w[--a --b]],
    required_if_eq: %w[--a x],
    required_if_eq_all: [[%w[--a x]]],
    required_unless_any: [%w[--a --b]],
    required_unless_all: [%w[--a --b]],
    hide: [true],
    help_heading: ["H"],
    env: ["E"],
    env_fallback: ["F"],
    deprecated_env: ["D"],
    double_dash: [U::SpecDoubleDashChoices::Required],
    choices: [%w[a b]],
    validate: ["int(value) > 0"],
    validate_error: ["bad"],
    choices_run: ["ls"],
    usage: ["<x>"],
    help_first_line: ["first"],
    effect: [U::SpecCommandEffect::Write],
    complete: [U::SpecComplete.new("f")],
  }.freeze

  COMMAND_ARGS = {
    surface: ["s"],
    available_if: ["x"],
    name: ["n"],
    alias: ["a"],
    aliases: [%w[a b]],
    hidden_alias: ["h"],
    hidden_aliases: [%w[h i]],
    flag: [U::SpecFlag.from_str("--f")],
    flags: [[U::SpecFlag.from_str("--f")]],
    arg: [U::SpecArg.from("<a>")],
    args: [[U::SpecArg.from("<a>")]],
    help: ["h"],
    help_long: ["hl"],
    help_md: ["hm"],
    hide: [true],
    subcommand_required: [true],
    subcommand_help_heading: ["H"],
    subcommand_value_name: ["V"],
    term_width: [90],
    max_term_width: [100],
    external_subcommand: [true],
    disable_help_flag: [true],
    disable_help_subcommand: [true],
    disable_version_flag: [true],
    args_override_self: [false],
    subcommand_negates_reqs: [true],
    args_conflicts_with_subcommands: [true],
    subcommand_precedence_over_arg: [true],
    allow_missing_positional: [true],
    effect: [U::SpecCommandEffect::Write],
    deprecated: ["old"],
    deprecated_warn_at: ["1.0"],
    deprecated_remove_at: ["2.0"],
    restart_token: ["--"],
    subcommand: [U::SpecCommand.default],
    subcommands: [[U::SpecCommand.default]],
    before_help: ["b"],
    before_help_long: ["bl"],
    before_help_md: ["bm"],
    after_help: ["a"],
    after_help_long: ["al"],
    after_help_md: ["am"],
    example: ["ls"],
    example_with_help: %w[ls H h],
  }.freeze

  def test_every_builder_method_sets_something_and_answers_the_builder
    arg_args = U::FEATURES.include?("unstable_choices_env") ? ARG_ARGS.merge(choices_env: ["E"]) : ARG_ARGS
    { F => FLAG_ARGS, A => arg_args, C => COMMAND_ARGS }.each do |klass, methods|
      assert_equal methods.keys.sort, (klass.public_instance_methods(false) - %i[build debug]).sort, klass

      unchanged = methods.reject do |name, args|
        builder = klass.new
        before = builder.debug
        assert_same builder, builder.public_send(name, *args), "#{klass}##{name}"
        before != builder.debug
      end

      assert_empty unchanged.keys, "#{klass} methods that changed nothing"
    end
  end

  def test_an_unfrozen_builder_reaches_another_ractor_as_its_own_copy
    [F, A, C].each do |klass|
      name = klass.name.sub("Ferro::UsageLib::", "")
      result = run_ractor_script(<<~RUBY)
        klass = Ferro::UsageLib.const_get(#{name.dump})
        builder = klass.new.name("original")
        built = Ractor.new(builder) { |copy| copy.name("changed").build.name }.value
        [built, builder.build.name, Ractor.new(klass.new.freeze) { |shared| Ractor.shareable?(shared) }.value]
      RUBY

      assert_equal ["changed", "original", true], result
    end
  end

  def test_require_and_alias_keep_usages_names
    flag = F.new.long("a").require("--b").build
    cmd = C.new.name("x").alias("y").build

    assert_equal [["--b"], ["y"]], [flag.requires, cmd.aliases]
  end
end
