# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage has Docs::Cli only with cli-help; test_features.rb checks that a build
# without it lacks it.
return unless Ferro::UsageLib::FEATURES.include?("cli-help")

# Help pages (usage-lib 7.5.0 src/docs/cli/mod.rs).
class TestDocs < Minitest::Test
  include UsageSuite

  C = Ferro::UsageLib::Docs::Cli

  PROOF = File.read(File.join(UsageSuite::FIXTURES, "proof.usage.kdl"))

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.5.0's docs::cli,
  #   src/docs/cli/mod.rs:1379-1418

  def test_flag_aliases_do_not_leak_into_interactive_help
    spec = spec(%(bin "ex"\nflag "-t -f --tail --follow" help="Follow output"\n))

    [false, true].each do |long|
      page = C.render_help(spec, spec.cmd, long)

      assert_includes page, "-t, --tail"
      refute_includes page, "aliases:"
    end
  end

  def test_a_hidden_ancestor_claim_keeps_help_off_the_page
    spec = spec(<<~KDL)
      bin "ex"
      flag "--help" global=#true hide=#true help="the CLI's own, and invisible"
      cmd inner help="a command" {
          flag "--plain" help="its own"
      }
    KDL
    inner = spec.cmd.subcommands.fetch("inner")

    [false, true].each do |long|
      page = C.render_help(spec, inner, long)

      refute_includes page, "--help"
      assert_includes page, "-h"
    end
  end

  # SPDX-SnippetEnd

  def test_proofs_help_is_its_spec
    proof = spec(PROOF)
    short = C.render_help(proof, proof.cmd, false)
    long = C.render_help(proof, proof.cmd, true)

    assert_includes short, "Run your project's tests and builds on your spare computers"
    assert_includes long, "Proof sends your project"
    assert_includes C.render_help(proof, proof.cmd.find_subcommand("run"), false), "--os <os>"
  end

  def test_styles
    proof = spec(PROOF)
    plain = C.render_help_styled(proof, proof.cmd, false, C::Style::PLAIN)
    coloured = C.render_help_styled(proof, proof.cmd, false, C::Style::COLOURED)

    assert_equal C.render_help(proof, proof.cmd, false), plain
    refute_includes plain, "\e["
    assert_includes coloured, "\e["
    assert_includes [C::Style::PLAIN, C::Style::COLOURED], C::Style.auto
    assert_equal "Style { coloured: true }", C::Style::COLOURED.debug
    assert_same C::Style::PLAIN, C::Style::PLAIN.dup
    assert_raises(TypeError) { C.render_help_styled(proof, proof.cmd, false, true) }
    assert_raises(NoMethodError) { C::Style.new(true) }
  end

  # usage takes a bool (src/docs/cli/mod.rs:9-40), and magnus would read
  # any Ruby value's truth, so anything but true or false is refused.
  def test_long_is_true_or_false
    proof = spec(PROOF)
    ["yes", 1, nil].each do |long|
      assert_raises(TypeError) { C.render_help(proof, proof.cmd, long) }
      assert_raises(TypeError) { C.render_help_styled(proof, proof.cmd, long, C::Style::PLAIN) }
      assert_raises(TypeError) { C.render_runtime_help(proof, proof.cmd, long, C::Style::PLAIN, nil) }
    end
  end

  def test_runtime_help_lists_what_choices_run_prints
    spec = spec(%(bin "ex"\narg "<x>" help="a thing" { choices run="echo listed-value" }\n))

    assert_includes C.render_help(spec, spec.cmd, true), "output of `echo listed-value`"
    assert_includes C.render_runtime_help(spec, spec.cmd, true, C::Style::PLAIN, nil), "possible values: listed-value"
  end

  # The page runs each choices command, so it runs without the GVL
  # (UsageSuite#releases_during).
  def test_runtime_help_releases_the_gvl
    spec = spec(%(bin "ex"\narg "<x>" help="a thing" { choices run="echo listed-value" }\n))
    page = assert_released { C.render_runtime_help(spec, spec.cmd, true, C::Style::PLAIN, nil) }

    assert_includes page, "possible values: listed-value"
  end
end
