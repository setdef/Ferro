# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Building and changing a spec (docs/contributors/design/gems/usage_lib.md, "The
# spec model"): each object owns its value, readers answer frozen copies,
# writers replace a field.
class TestChange < Minitest::Test
  include UsageSuite

  def test_a_writer_changes_the_spec_and_kdl_shows_it
    spec = spec(%(bin "mycli"))
    spec.name = "My CLI"
    spec.about = "Does things"

    assert_equal "My CLI", spec.name
    assert_equal "Does things", spec.about
    assert_includes spec.to_s, %(about "Does things")
  end

  def test_a_nested_value_changes_through_a_copy_written_back
    spec = spec(%(bin "mycli"\nflag "-v --verbose"))
    assert_raises(FrozenError) { spec.cmd.help = "lost" }
    assert_raises(FrozenError) { spec.name << "lost" }

    cmd = spec.cmd.dup
    cmd.help = "Prints a file"
    flag = cmd.flags.first.dup
    flag.help = "Talk more"
    cmd.flags = [flag, *cmd.flags.drop(1)]
    spec.cmd = cmd

    assert_equal "Prints a file", spec.cmd.help
    assert_equal "Talk more", spec.cmd.flags.first.help
  end

  def test_a_writer_stores_a_copy_of_its_argument
    spec = spec(%(bin "mycli"))
    cmd = spec.cmd.dup
    spec.cmd = cmd
    cmd.help = "after"

    assert_nil spec.cmd.help
  end

  def test_a_copy_does_not_follow_the_original
    flag = U::SpecFlag.default
    copy = flag.dup
    flag.name = "original"
    copy.name = "copy"

    assert_equal "original", flag.name
    assert_equal "copy", copy.name
  end

  def test_writers_convert_each_kind_of_field
    flag = U::SpecFlag.default
    flag.short = %w[v V]
    flag.var_min = 2
    flag.global = true
    flag.action = U::SpecFlagAction::Version
    flag.admonitions = [U::SpecAdmonition.note("careful")]
    flag.required_if_eq = [U::SpecRequiredIfEq.new("a", "b")]
    flag.arg = U::SpecArg.from("<file>")
    flag.long = ["verbose"]

    assert_equal %w[v V], flag.short
    assert_equal 2, flag.var_min
    assert flag.global
    assert_same U::SpecFlagAction::Version, flag.action
    assert_equal [U::SpecAdmonition.note("careful")], flag.admonitions
    assert_equal "file", flag.arg.name
    flag.var_min = nil

    assert_nil flag.var_min
  end

  def test_a_hash_field_keeps_its_order
    cmd = U::SpecCommand.default
    b = U::SpecCommand.default.tap { |command| command.name = "b" }
    a = U::SpecCommand.default.tap { |command| command.name = "a" }
    cmd.subcommands = { "b" => b, "a" => a }

    assert_equal %w[b a], cmd.subcommands.keys
  end

  def test_a_writer_refuses_what_rust_would_not_compile
    flag = U::SpecFlag.default

    assert_raises(TypeError) { flag.global = "yes" }
    assert_raises(TypeError) { flag.name = 1 }
    assert_raises(TypeError) { flag.short = ["vv"] }
    assert_raises(RangeError) { flag.var_min = -1 }
    assert_raises(TypeError) { flag.action = :set }
    assert_raises(TypeError) { flag.arg = U::SpecCommand.default }
    assert_raises(EncodingError) { flag.name = "\xFF".b.force_encoding(Encoding::UTF_8) }
    assert_raises(FrozenError) { flag.freeze.name = "x" }
  end

  def test_default_is_usages_default
    assert_equal "", U::Spec.default.name
    assert U::SpecChoices.default.strict
    assert_equal U::SpecChoice.new("", nil, false, []), U::SpecChoice.default
    assert_equal U::SpecChoiceAlias.new("", false), U::SpecChoiceAlias.default
    refute_predicate U::SpecCommand.default, :frozen?
    assert_equal U::SpecFlag.default.debug, U::SpecFlag.default.dup.debug
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the constructors of usage-lib 7.5.0 src/spec/

  def test_the_constructors_are_usages
    assert_equal "ls", U::Spec::Cmd::SpecExample.new("ls").code
    assert_equal %w[Tips more], U::Spec::Cmd::SpecHeading.new("Tips", "more").then { |h| [h.title, h.help] }
    assert_equal [2, "bad"], U::SpecExitCode.new(2, "bad").then { |c| [c.code, c.help] }
    assert_equal %w[a b], U::SpecChoices.new(%w[a b]).choices
    assert_equal "json", U::SpecOutput.new("json").name
    assert_equal "P_", U::SpecUnknownEnv.new("P_").prefix
    assert_equal "file", U::SpecComplete.new("file").name
    refute U::SpecMount.new("x").overrides_default
    assert U::SpecMount.overriding_default("x").overrides_default
    group = U::SpecGroup.new("input", %w[--file --url])

    assert_equal %w[--file --url], group.members
    refute group.required
  end

  def test_a_builder_and_a_field_of_one_name_part_by_arity
    example = U::Spec::Cmd::SpecExample.new("ls")

    assert_same example, example.header("List").help("Lists files").lang("sh")
    assert_equal %w[List sh], [example.header, example.lang]
    output = U::SpecOutput.new("json").framing(U::Framing::Json).media_type("application/json").default_output

    assert_same U::Framing::Json, output.framing
    assert output.default
    assert_equal %w[A B], U::SpecUnknownEnv.new("P_").allow("A").allow("B").allow
    complete = U::SpecComplete.new("f").run("ls").descriptions(true)

    assert_equal ["ls", true], [complete.run, complete.descriptions]
    assert_raises(ArgumentError) { example.header("a", "b") }
    assert_raises(FrozenError) { example.freeze.header("x") }
  end

  # SPDX-SnippetEnd

  def test_a_parser_holds_the_spec_as_it_was
    spec = spec(%(bin "ex"\nflag "--name <name>"))
    parser = U::Parser.new(spec).with_env({})
    spec.cmd = U::SpecCommand.default

    assert_equal ["name"], parser.parse(%w[ex --name x]).flags.keys.map(&:name)
  end

  def test_an_unfrozen_spec_reaches_another_ractor_as_its_own_copy
    result = run_ractor_script(<<~RUBY)
      spec = Ferro::UsageLib::Spec.from_str(%(bin "original"))
      changed = Ractor.new(spec) do |copy|
        copy.bin = "changed"
        copy.bin
      end.value
      original = spec.bin
      frozen = spec.freeze
      [changed, original, Ractor.new(frozen) { |shared| [shared.bin, Ractor.shareable?(shared)] }.value]
    RUBY

    assert_equal ["changed", "original", ["original", true]], result
  end

  def test_marshal_still_refuses_a_spec
    error = assert_raises(TypeError) { Marshal.dump(spec(%(bin "x"))) }

    assert_equal "no _dump_data is defined for class Ferro::UsageLib::Spec", error.message
  end

  def test_the_hidden_multicall_set_is_unbound
    refute_respond_to U::Spec.default, :multicall_set
  end
end
