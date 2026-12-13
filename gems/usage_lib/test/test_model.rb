# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The spec model's readers and methods (usage-lib 7.6.0 src/spec/), read from
# Proof's spec and from small ones.
class TestModel < Minitest::Test
  include UsageSuite

  PROOF = File.read(File.join(UsageSuite::FIXTURES, "proof.usage.kdl"))

  def proof
    @proof ||= spec(PROOF)
  end

  def run_command
    proof.cmd.find_subcommand("run")
  end

  def test_the_spec_reads_its_metadata
    assert_equal "Proof", proof.name
    assert_equal "proof", proof.bin
    assert_equal "1.0.0", proof.version
    assert_equal "setdef", proof.author
    assert_equal "MIT", proof.license
    assert_equal "https://github.com/setdef/Proof", proof.repository
    assert_equal "2.0.0", proof.min_usage_version
    assert_same U::UnknownFlags::Error, proof.unknown_flags
    assert_equal "PROOF_", proof.unknown_env.prefix
    refute proof.is_empty
    assert spec("").is_empty
  end

  def test_the_root_command_holds_its_subcommands_in_order
    names = proof.cmd.subcommands.keys

    assert_equal %w[run watch logs cancel download status login logout verify skill server runner hook], names
    assert_equal names, proof.cmd.subcommands.values.map(&:name)
    assert_includes proof.cmd.all_subcommands.map(&:full_cmd), %w[server setup]
    assert_nil proof.cmd.find_subcommand("nope")
    assert proof.cmd.subcommands.fetch("skill").subcommand_required
  end

  def test_a_command_reads_its_flags_and_args
    run = run_command

    assert_equal %w[run], run.full_cmd
    assert_equal %w[task args], run.args.map(&:name)
    refute run.args.first.required
    assert run.args.last.var
    os = run.flags.find { |flag| flag.name == "os" }

    assert_equal ["os"], os.long
    assert os.var
    assert_equal %w[linux macos windows any all], os.arg.choices.choices
    assert os.arg.choices.strict
    label = run.flags.find { |flag| flag.name == "label" }

    refute label.arg.choices.strict
    assert_equal ["--download"], run.flags.find { |flag| flag.name == "output" }.requires
    assert_equal ["C"], run.flags.find { |flag| flag.name == "project" }.short
  end

  def test_groups_exit_codes_examples_and_effects
    run = run_command

    assert_equal ["what"], run.groups.map(&:name)
    assert_equal %w[task --script], run.groups.first.members
    assert run.groups.first.required
    assert_equal [0, 2, 75, 78, 124, 130, 137, 141, 143], run.exit_codes.map(&:code)
    assert_equal "proof run test", run.examples.first.code
    assert_equal "Run a task", run.examples.first.header
    assert_same U::SpecCommandEffect::Write, run.effect
    assert_same U::SpecCommandEffect::Write, run.max_effect
    assert_same U::SpecCommandEffect::Destructive, proof.cmd.find_subcommand("cancel").effect
  end

  def test_global_flags_are_on_the_root
    root = proof.cmd.flags

    assert(root.select(&:global).map(&:name).then { |names| (%w[no-color no-input quiet debug version] - names).empty? })
    assert_same U::SpecFlagAction::Set, root.find { |flag| flag.name == "quiet" }.action
  end

  def test_every_reader_of_every_class_answers
    objects = [
      proof,
      proof.cmd,
      run_command,
      *run_command.flags,
      *run_command.args,
      run_command.groups.first,
      run_command.exit_codes.first,
      run_command.examples.first,
      proof.unknown_env,
      run_command.flags.find { |flag| flag.name == "os" }.arg.choices,
]
    objects.each do |object|
      object.class.public_instance_methods(false).each do |name|
        next unless object.method(name).arity.zero?

        value = object.public_send(name)

        assert(value.nil? || value.frozen?, "#{object.class}##{name} gave an unfrozen #{value.class}") unless %i[debug to_s usage env_names].include?(name)
      end
    end
  end

  def test_a_reader_answers_a_frozen_shareable_copy_that_dup_makes_the_callers_own
    [proof.cmd, run_command.flags.first, run_command.args.first, run_command.groups.first].each do |object|
      assert_predicate object, :frozen?
      assert Ractor.shareable?(object), object.class
      copy = object.dup

      refute_predicate copy, :frozen?
      refute_same object, copy
      assert_equal object.debug, copy.debug
      assert_raises(FrozenError) { object.name = "changed" }
    end
  end

  def test_only_a_type_usage_constructs_has_new
    [
      U::Spec,
      U::SpecCommand,
      U::SpecFlag,
      U::SpecArg,
      U::SpecClause,
      U::SpecView,
      U::SpecFlagSet,
      U::SpecUse,
].each do |klass|
      assert_raises(NoMethodError) { klass.new }
      assert_raises(NoMethodError) { klass.allocate }
    end
    refute_respond_to U::SpecUse, :default
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the flag and argument forms usage-lib 7.6.0 reads,
  #   src/spec/flag.rs:1259-1404 and src/spec/arg.rs:804-935

  def test_a_flag_reads_from_its_spec_form
    flag = U::SpecFlag.from_str("-f --force")

    assert_equal "force", flag.name
    assert_equal ["f"], flag.short
    assert_equal ["force"], flag.long
    assert_nil flag.arg
    assert_equal "-f --force", flag.to_s
    assert flag.debug.start_with?('SpecFlag { name: "force"'), flag.debug
    valued = U::SpecFlag.from_str("--os <os>")

    assert_equal "os", valued.arg.name
    refute valued.allow_hyphen_values
    assert_equal [], valued.env_names.to_a
    assert_kind_of Enumerator, valued.env_names
  end

  # usage-lib 7.6.0 src/spec/flag.rs:340 and src/spec/arg.rs:219 chain `env`,
  # `env_fallback`, and `deprecated_env`, in that order.
  def test_a_flag_and_an_argument_answer_their_env_names_in_precedence_order
    flag = spec(%(flag "--os <os>" env="EX_OS" env_fallback="EX_OLD_OS" deprecated_env="EX_SYSTEM"\n)).cmd.flags.first
    arg = spec(%(arg "[dir]" env="EX_DIR" env_fallback="EX_OLD_DIR" deprecated_env="EX_FOLDER"\n)).cmd.args.first

    assert_equal %w[EX_OS EX_OLD_OS EX_SYSTEM], flag.env_names.to_a
    assert_equal %w[EX_DIR EX_OLD_DIR EX_FOLDER], arg.env_names.to_a
    assert_equal [], U::SpecArg.from_str("[dir]").env_names.to_a
  end

  def test_an_argument_reads_from_its_spec_form
    arg = U::SpecArg.from_str("[args]...")

    assert_equal "args", arg.name
    refute arg.required
    assert arg.var
    assert_same U::SpecDoubleDashChoices::Optional, arg.double_dash
    assert_same U::SpecDoubleDashChoices::Optional, U::SpecDoubleDashChoices.default
    assert_raises(U::Error::UsageErr::InvalidInput) { U::SpecArg.from_str("<a> [b]") }
    assert_equal "a", U::SpecArg.from("<a> [b]").name
  end

  # SPDX-SnippetEnd

  # The computed usage string is a class method that takes the receiver, as
  # Rust's SpecFlag::usage(&flag) does, since the field has the instance
  # method's name (usage-lib 7.6.0 src/spec/flag.rs:120 and :924).
  def test_a_flags_usage_follows_a_change_made_through_a_writer
    flag = U::SpecFlag.from_str("-f --force")

    assert_equal "-f --force", U::SpecFlag.usage(flag)
    flag.short = []
    flag.long = ["quiet"]
    flag.name = "quiet"

    assert_equal "-f --force", flag.usage
    assert_equal U::SpecFlag.from_str("--quiet").usage, U::SpecFlag.usage(flag)
    assert_equal "--quiet", U::SpecFlag.usage(flag)
    assert_equal "--quiet", flag.to_s
  end

  def test_an_arguments_usage_follows_a_change_made_through_a_writer
    arg = U::SpecArg.from_str("<file>")

    assert_equal "<file>", U::SpecArg.usage(arg)
    arg.name = "path"

    assert_equal "<file>", arg.usage
    assert_equal U::SpecArg.from_str("<path>").usage, U::SpecArg.usage(arg)
  end

  def test_a_commands_usage_follows_a_change_made_through_a_writer
    command = U::SpecCommand.default
    command.full_cmd = ["mycli"]

    assert_equal "mycli", U::SpecCommand.usage(command)
    command.flags = [U::SpecFlag.from_str("--force")]

    assert_equal "", command.usage
    assert_equal "mycli [--force]", U::SpecCommand.usage(command)
  end

  def test_a_clauses_usage_follows_a_change_made_through_a_writer
    clause = U::SpecClause.default

    assert_equal "", U::SpecClause.usage(clause)
    arg = U::SpecArg.from_str("<a>")
    clause.args = [arg]
    clause.separator = ","
    inner = U::SpecArg.usage(arg)

    assert_equal "", clause.usage
    assert_equal "[#{inner} [, #{inner}]…]", U::SpecClause.usage(clause)
  end

  def test_usage_as_a_class_method_takes_only_its_own_class
    assert_raises(TypeError) { U::SpecFlag.usage(U::SpecArg.from_str("<a>")) }
    assert_raises(TypeError) { U::SpecClause.usage("x") }
    assert_raises(ArgumentError) { U::SpecCommand.usage }
  end

  def test_selectors_answer_their_fields_by_name
    assert_equal({ flag: "--format", value: "json" }, U::Selector::Value.new("--format", "json").deconstruct_keys(nil))
    assert_equal({ flag: "--json" }, U::Selector::Present.new("--json").deconstruct_keys(nil))
    assert_pattern { U::Selector::Value.new("--format", "json") => U::Selector::Value(flag: "--format", value: "json") }
  end

  # The method `run()` and the field `run` of one name: the field keeps the
  # name on the instance, and the method is a class method that takes the
  # receiver, as Rust's `SpecChoices::run(&choices)` is written
  # (usage-lib 7.6.0 src/spec/choices.rs:36 and :105).
  def test_the_run_method_of_choices_is_a_class_method_that_takes_the_receiver
    plain = spec(%(arg "<x>" { choices "a" "b" }\n)).cmd.args.first.choices
    run = spec(%(arg "<x>" { choices "a" run="echo b" }\n)).cmd.args.first.choices.dup

    assert_nil U::SpecChoices.run(plain)
    assert_equal "echo b", U::SpecChoices.run(run)
    run.run = "echo c"

    assert_equal "echo c", U::SpecChoices.run(run)
    run.run = nil

    assert_nil U::SpecChoices.run(run)
    assert_raises(TypeError) { U::SpecChoices.run("echo") }
    assert_raises(ArgumentError) { U::SpecChoices.run }
  end

  def test_flags_and_args_compare_by_name
    one = U::SpecFlag.from_str("-f --force")
    other = U::SpecFlag.from_str("--force")

    assert_equal one, other
    assert_equal one.hash, other.hash
    assert_equal 1, { one => 1 }.fetch(other)
    refute_equal one, U::SpecFlag.from_str("--quiet")
    assert_equal U::SpecArg.from_str("<a>"), U::SpecArg.from_str("[a]")
  end

  def test_choices_match_and_run
    choices = spec(%(arg "<x>" { choices "a" "b" }\n)).cmd.args.first.choices

    assert_equal %w[a b], choices.values
    assert choices.matches("a")
    refute choices.matches("c")
    assert_nil choices.env
    assert_equal [], choices.values_from_run(nil)
    run = spec(%(arg "<x>" { choices "a" run="echo b; echo c" }\n)).cmd.args.first.choices

    assert_equal "echo b; echo c", run.run
    assert_equal %w[b c], run.values_from_run(nil)
    assert_equal %w[a b c], run.resolved_values({ "X" => "1" })
  end

  # Both run the choices' command, so both run without the GVL
  # (UsageSuite#releases_during).
  def test_running_the_choices_command_releases_the_gvl
    run = spec(%(arg "<x>" { choices "a" run="echo b; echo c" }\n)).cmd.args.first.choices

    assert_equal %w[b c], assert_released("values_from_run") { run.values_from_run(nil) }
    assert_equal %w[a b c], assert_released("resolved_values") { run.resolved_values(nil) }
  end

  # usage-lib 7.6.0 src/spec/effect.rs:30 and src/spec/output.rs:79 derive
  # `Ord`, so core's `Ord::max` and `Ord::min` are bound: one of the two
  # values, and on a tie `max` answers the argument and `min` the receiver (a
  # variant has one value, so a tie answers that value either way).
  def test_ordered_enums_answer_max_and_min_as_ord_does
    [[U::SpecCommandEffect, :Read, :Destructive], [U::Framing, :Text, :Jsonl]].each do |enum, low, high|
      assert_same enum.const_get(high), enum.const_get(low).max(enum.const_get(high))
      assert_same enum.const_get(high), enum.const_get(high).max(enum.const_get(low))
      assert_same enum.const_get(low), enum.const_get(low).min(enum.const_get(high))
      assert_same enum.const_get(low), enum.const_get(high).min(enum.const_get(low))
      assert_same enum.const_get(low), enum.const_get(low).max(enum.const_get(low))
      assert_same enum.const_get(low), enum.const_get(low).min(enum.const_get(low))
    end
  end

  def test_an_ordered_enum_refuses_max_and_min_of_another_class
    error = assert_raises(TypeError) { U::Framing::Text.max(U::SpecCommandEffect::Read) }

    assert_equal "wrong argument type Ferro::UsageLib::SpecCommandEffect (expected Ferro::UsageLib::Framing)", error.message
    assert_raises(TypeError) { U::SpecCommandEffect::Read.min("read") }
  end

  def test_fieldless_enums_are_frozen_constants
    effect = U::SpecCommandEffect

    assert_same effect::Write, effect.from_str("write")
    assert_equal "write", effect::Write.to_s
    assert_equal "write", effect::Write.as_str
    assert_equal ["read-only", "modifies state", "destructive"], [effect::Read, effect::Write, effect::Destructive].map(&:label)
    assert_equal %w[read write destructive], [effect::Read, effect::Write, effect::Destructive].map(&:to_s)
    assert_operator effect::Write, :>, effect::Read
    assert_equal [effect::Read, effect::Write, effect::Destructive], [effect::Destructive, effect::Read, effect::Write].sort
    assert_equal "Write", effect::Write.debug
    error = assert_raises(U::Error::EnumParseError) { effect.from_str("maybe") }

    assert_equal "invalid enum value `maybe`", error.message
    assert_same U::Framing::Text, U::Framing.default
    assert U::Framing::Jsonl.is_streaming
    assert_same U::SpecFlagAction::Set, U::SpecFlagAction.default
    assert_equal "set", U::SpecFlagAction::Set.as_str
    assert_same U::UnknownFlags::Value, U::UnknownFlags.default
    assert_same U::Spec::DataTypes::SpecDataTypes::Null, U::Spec::DataTypes::SpecDataTypes.default
    assert_raises(NoMethodError) { effect.new }
    assert_same effect::Write, effect::Write.dup
  end

  # A fieldless enum's value is one object, so a copy that Ruby was told not to
  # freeze can't exist.
  def test_a_fieldless_enum_value_refuses_an_unfrozen_clone
    effect = U::SpecCommandEffect::Write

    assert_same effect, effect.clone
    assert_same effect, effect.clone(freeze: true)
    error = assert_raises(ArgumentError) { effect.clone(freeze: false) }

    assert_equal "can't unfreeze Ferro::UsageLib::SpecCommandEffect", error.message
  end

  def test_module_paths_name_the_same_classes
    assert_same U::SpecFlag, U::Spec::Flag::SpecFlag
    assert_same U::SpecArg, U::Spec::Arg::SpecArg
    assert_same U::SpecCommand, U::Spec::Cmd::SpecCommand
    assert_same U::SpecChoices, U::Spec::Choices::SpecChoices
  end

  # usage-lib 7.6.0 re-exports SpecUse and the three `_ref` functions at its
  # root (src/lib.rs:16-24), and the module spec::flagset holds SpecUse too.
  def test_the_root_names_what_usage_re_exports
    assert_same U::SpecUse, U::Spec::Flagset::SpecUse
    assert_equal "Ferro::UsageLib::SpecUse", U::SpecUse.name
    run = run_command

    assert_equal U.effective_exit_codes(proof, [run]).map(&:code), U.effective_exit_codes_ref(proof, [run]).map(&:code)
    assert_equal U.effective_outputs(proof, [run]), U.effective_outputs_ref(proof, [run])
    assert_nil U.effective_select(proof, [run])
    assert_nil U.effective_select_ref(proof, [run])
    assert_equal run.exit_codes.map(&:code), U.effective_exit_codes_ref(proof, [run]).map(&:code)
    assert_raises(TypeError) { U.effective_exit_codes_ref("proof", [run]) }
    assert_raises(TypeError) { U.effective_outputs_ref("proof", [run]) }
    assert_raises(TypeError) { U.effective_select_ref("proof", [run]) }
  end

  def test_effective_exit_codes_and_outputs
    run = run_command

    assert_equal run.exit_codes.map(&:code), U.effective_exit_codes(proof, [run]).map(&:code)
    assert_equal [], U.effective_outputs(proof, [run])
    assert_nil U.effective_select(proof, [run])
    refute U::Spec::Output.has_outputs(proof, [run])
  end

  def test_unknown_env_names_what_the_spec_does_not_declare
    spec = spec(%(unknown_env prefix="APP_"\nflag "--token <t>" env="APP_TOKEN"\n))

    assert_equal ["APP_TYPO"], spec.unknown_env.unknown(spec, %w[APP_TOKEN APP_TYPO HOME])
    assert_equal ["APP_TOKEN"], U::Spec::UnknownEnv.declared_env_names(spec)
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the test of usage-lib 7.6.0
  #   src/spec/unknown_env.rs:287-322

  def test_a_commands_env_nodes_count_as_declared_names_hidden_ones_too
    spec = spec(<<~KDL)
      name "ex"
      unknown_env prefix="EX_" {
          allow "EX_LIBRARY"
      }
      env "EX_HOME"
      cmd "serve" {
          env "EX_CERTS" hide=#true
      }
    KDL

    assert_equal %w[EX_CERTS EX_HOME], U::Spec::UnknownEnv.declared_env_names(spec).to_a.sort
    assert_equal ["EX_TYPO"], spec.unknown_env.unknown(spec, %w[EX_HOME EX_CERTS EX_LIBRARY EX_TYPO HOME])
  end

  # SPDX-SnippetEnd

  def test_data_structs_debug_as_rust
    assert_equal 'SpecRequiredIfEq { selector: "a", value: "b" }', U::SpecRequiredIfEq.new("a", "b").debug
    assert_equal 'SpecChoiceAlias { value: "x", hide: true }', U::SpecChoiceAlias.new("x", true).debug
    assert_equal U::SpecAdmonitionKind::Note, U::SpecAdmonition.note("hi").kind
    assert_equal ["--format", "json"], U::Selector::Value.new("--format", "json").argv
  end

  # usage-lib 7.6.0 src/spec/admonition.rs:19-31
  def test_an_admonition_is_made_as_a_note_or_a_warning
    note = U::SpecAdmonition.note("careful")
    warning = U::SpecAdmonition.warning("careful")

    assert_same U::SpecAdmonitionKind::Note, note.kind
    assert_same U::SpecAdmonitionKind::Warning, warning.kind
    assert_equal "careful", warning.text
    refute_equal note, warning
  end

  # usage-lib 7.6.0 src/spec/output.rs:220-232: the output's own flag selects
  # it by being present, and else the command's select flag selects it by the
  # output's name.
  def test_an_output_answers_how_it_is_asked_for
    plain = spec(%(flag "--json"\noutput "text"\noutput "json" select="--json"\n))
    chosen = spec(%(cmd "show" {\n    flag "--format <format>"\n    select "--format"\n    output "text"\n}\n)).cmd.find_subcommand("show")

    assert_nil plain.outputs.first.select_argv(plain.cmd)
    assert_equal U::Selector::Present.new("--json"), plain.outputs.last.select_argv(plain.cmd)
    assert_equal U::Selector::Value.new("--format", "text"), chosen.outputs.first.select_argv(chosen)
  end
end
