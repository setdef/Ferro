# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Spec's own changes (docs/contributors/design/gems/usage_lib.md, "Methods that
# change a spec" and "The deprecated parse_spec"), ported from usage-lib 7.5.0's
# tests in src/spec/mod.rs.
class TestSpecChanges < Minitest::Test
  include UsageSuite

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.5.0 src/spec/mod.rs:1805-1819,
  #   :2661-2677, and :2817-2881

  def test_repository_merges_like_the_other_optionals
    generated = spec(%(bin "mise"))
    extra = spec(%(repository "https://github.com/jdx/mise"))

    assert_nil generated.merge(extra)
    assert_equal "https://github.com/jdx/mise", generated.repository
    assert_equal "https://github.com/jdx/mise", extra.repository
  end

  def test_resolving_mounts_replaces_the_unresolved_synopsis
    spec = spec(%(bin ex\nmount run=tasks synopsis="[TASK] [ARGS]…"))

    assert_includes spec.cmd.usage, "[TASK] [ARGS]…"
    assert_nil spec.resolve_mount_outputs({ "tasks" => "cmd build" })
    assert_empty spec.cmd.mounts
    assert_equal "[SUBCOMMAND]", spec.cmd.usage
    assert_equal "build", spec.cmd.subcommands.fetch("build").usage
  end

  def test_restamping_a_grafted_tree_matches_writing_it_out_and_reading_it_back
    host = spec(%(name "host"\nbin "host"\ncmd "plugins" {\n  external_subcommand #true\n}\n))
    plugin = spec(%(name "formatter"\nbin "formatter"\narg "[path]"\ncmd "check" {\n  flag "--fix"\n}\n))
    grafted = host.dup
    cmd = grafted.cmd.dup
    plugins = cmd.subcommands.fetch("plugins").dup
    plugins.subcommands = plugins.subcommands.merge("formatter" => plugin.cmd)
    cmd.subcommands = cmd.subcommands.merge("plugins" => plugins)
    grafted.cmd = cmd

    assert_nil grafted.restamp
    reparsed = spec(grafted.to_s)
    path = lambda do |spec, words|
      found = words.reduce(spec.cmd) { |command, word| command.find_subcommand(word) }
      [found.full_cmd, found.usage]
    end
    [[], %w[plugins], %w[plugins formatter], %w[plugins formatter check]].each do |words|
      assert_equal path.(reparsed, words), path.(grafted, words), words.inspect
    end
    assert_equal %w[plugins formatter], path.(grafted, %w[plugins formatter]).first
    assert_includes path.(grafted, %w[plugins]).last, "[SUBCOMMAND]"
    refute_nil grafted.cmd.find_subcommand("plugins").find_subcommand("formatter")
  end

  # SPDX-SnippetEnd

  def test_a_missing_mount_output_raises_usages_error
    spec = spec(%(bin ex\nmount run=tasks))

    assert_raises(U::Error::UsageErr::MissingMountOutput) { spec.resolve_mount_outputs({}) }
  end

  def test_a_frozen_spec_refuses_every_change
    spec = spec(%(bin ex)).freeze

    assert_raises(FrozenError) { spec.restamp }
    assert_raises(FrozenError) { spec.merge(spec(%(bin other))) }
    assert_raises(FrozenError) { spec.resolve_mount_outputs({}) }
    assert_raises(TypeError) { spec(%(bin ex)).merge("bin other") }
  end

  def test_a_spec_from_a_command_names_itself_after_it
    cmd = U::SpecCommand.default
    cmd.name = "tool"
    cmd.help = "Does it"
    spec = U::Spec.from(cmd)

    assert_equal %w[tool tool Does\ it], [spec.name, spec.bin, spec.about]
    refute_predicate spec, :frozen?
  end

  def test_parse_spec_reads_as_from_str_and_warns_as_deprecated
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    spec = nil
    _, warning = capture_io { spec = U::Spec.parse_spec(%(bin "old")) }

    assert_equal "old", spec.bin
    assert_includes warning, "Ferro::UsageLib::Spec.parse_spec is deprecated"
    Warning[:deprecated] = false
    _, silent = capture_io { U::Spec.parse_spec(%(bin "old")) }

    assert_empty silent
  ensure
    Warning[:deprecated] = deprecated
  end
end
