# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "tmpdir"

# SpecEnv, an environment variable a command reads that is no flag's or
# argument's (usage-lib 7.5.0 src/spec/env.rs), and SpecCommand#envs, the list
# of them.
class TestSpecEnv < Minitest::Test
  include UsageSuite

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.5.0 src/spec/env.rs:155-259

  def test_declared_on_a_command_and_at_the_root
    spec = spec(<<~KDL)
      name "ex"
      env "EX_HOME" help="Where ex keeps its state"
      cmd "shell" {
          env "SHELL" help="The program to open" default_note="bash"
      }
    KDL
    shell = spec.cmd.subcommands.fetch("shell").envs.first

    assert_equal "EX_HOME", spec.cmd.envs.first.name
    assert_equal "SHELL", shell.name
    assert_equal "The program to open", shell.help
    assert_equal "bash", shell.default_note
  end

  def test_round_trips_through_kdl
    spec = spec(<<~KDL)
      name "ex"
      env "EX_HOME" help="Where ex keeps its state" hide=#true
      cmd "run" {
          env "TOOL_HOME" help="Sessions" long_help="More" default_note="~/.tool" deprecated="Use EX_HOME"
      }
    KDL
    again = spec(spec.to_s)

    assert_equal spec.cmd.envs, again.cmd.envs
    assert_equal spec.cmd.subcommands.fetch("run").envs, again.cmd.subcommands.fetch("run").envs
    assert_predicate again.cmd.envs.first, :hide
    assert_equal "More", again.cmd.subcommands.fetch("run").envs.first.help_long
  end

  def test_an_include_adds_to_the_variables_rather_than_replacing_them
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "common.usage.kdl"), %(env "EX_CACHE" help="Shared"\nenv "EX_HOME" help="From the include"\n))
      root = File.join(dir, "ex.usage.kdl")
      File.write(root, %(bin "ex"\nenv "EX_HOME" help="From the host"\nenv "EX_LOG"\ninclude file="./common.usage.kdl"\n))

      envs = U::Spec.parse_file(root).cmd.envs

      assert_equal [["EX_LOG", nil], ["EX_CACHE", "Shared"], ["EX_HOME", "From the include"]], envs.map { |env| [env.name, env.help] }
    end
  end

  # SPDX-SnippetEnd

  def test_a_deprecated_property_of_true_reads_as_the_word_deprecated
    spec = spec(%(cmd "a" {\n    env "X" deprecated=#true\n    env "Y" deprecated=#false\n}\n))
    x, y = spec.cmd.subcommands.fetch("a").envs

    assert_equal "deprecated", x.deprecated
    assert_nil y.deprecated
  end

  def test_the_constructor_is_usages_and_the_rest_is_its_default
    env = U::SpecEnv.new("EX_HOME")

    assert_equal "EX_HOME", env.name
    assert_equal [nil, nil, nil, nil, false], [env.help, env.help_long, env.default_note, env.deprecated, env.hide]
    assert_equal U::SpecEnv.default.debug.sub('name: ""', 'name: "EX_HOME"'), env.debug
    refute_predicate env, :frozen?
    assert_raises(ArgumentError) { U::SpecEnv.new }
    assert_raises(TypeError) { U::SpecEnv.new(nil) }
  end

  def test_a_builder_and_a_field_of_one_name_part_by_arity
    env = U::SpecEnv.new("SHELL")

    assert_same env, env.help("The program").help_long("More").default_note("bash").deprecated("Use X").hide(true)
    assert_equal ["The program", "More", "bash", "Use X", true], [env.help, env.help_long, env.default_note, env.deprecated, env.hide]
    assert_raises(ArgumentError) { env.help("a", "b") }
    assert_raises(TypeError) { env.hide("yes") }
    assert_raises(TypeError) { env.help(nil) }
    assert_raises(FrozenError) { env.freeze.help("x") }
  end

  def test_a_writer_stores_a_copy
    env = U::SpecEnv.new("A")
    env.name = "B"
    env.help = "text"
    env.help = nil
    env.deprecated = "old"
    env.hide = true

    assert_equal ["B", nil, "old", true], [env.name, env.help, env.deprecated, env.hide]
    assert_raises(TypeError) { env.name = nil }
    assert_raises(FrozenError) { env.freeze.name = "C" }
  end

  def test_debug_is_rusts
    env = U::SpecEnv.new("X").help("h").hide(true)

    assert_equal 'SpecEnv { name: "X", help: Some("h"), help_long: None, default_note: None, deprecated: None, hide: true }', env.debug
  end

  def test_equality_follows_the_derive_and_eql_and_hash_stay_rubys
    one = U::SpecEnv.new("A").help("h")
    other = U::SpecEnv.new("A").help("h")

    assert_equal one, other
    refute_equal one, U::SpecEnv.new("A")
    refute_equal one, "A"
    refute one.eql?(other)
    refute_equal one.hash, other.hash
  end

  def test_a_command_holds_a_copy_of_the_variables_it_is_given_and_reads_them_frozen
    cmd = U::SpecCommand.default
    env = U::SpecEnv.new("A")
    cmd.envs = [env]
    env.name = "changed"

    assert_equal ["A"], cmd.envs.map(&:name)
    assert_predicate cmd.envs, :frozen?
    assert_predicate cmd.envs.first, :frozen?
    assert_raises(FrozenError) { cmd.envs.first.name = "x" }
    assert_raises(TypeError) { cmd.envs = ["A"] }
    assert_equal [], U::SpecCommand.default.envs
  end

  def test_variables_written_to_a_command_reach_the_kdl
    spec = spec(%(bin "ex"))
    cmd = spec.cmd.dup
    cmd.envs = [U::SpecEnv.new("EX_HOME").help("State")]
    spec.cmd = cmd

    assert_includes spec.to_s, %(env EX_HOME help=State)
    assert_equal ["EX_HOME"], spec(spec.to_s).cmd.envs.map(&:name)
  end

  def test_the_debug_of_a_command_lists_its_variables
    assert_includes U::SpecCommand.default.debug, "envs: []"
    assert_includes spec(%(env "A")).cmd.debug, 'envs: [SpecEnv { name: "A"'
  end

  def test_the_module_of_the_crates_spec_env_holds_the_class
    assert_same U::SpecEnv, U::Spec::Env::SpecEnv
  end

  def test_a_copy_for_another_ractor_is_the_receivers_own
    result = run_ractor_script(<<~RUBY)
      env = Ferro::UsageLib::SpecEnv.new("A")
      changed = Ractor.new(env) { |copy| copy.help("x").help }.value
      [changed, env.help]
    RUBY

    assert_equal ["x", nil], result
  end
end
