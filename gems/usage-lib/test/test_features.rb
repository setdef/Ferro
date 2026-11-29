# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage-lib's offered features (doc/contributors/design/gems/usage-lib.md,
# "Cargo features"): each test passes in the build it runs in, the default or
# one FERRO_OPTIONS chose, and fails if a feature leaks into a build that did
# not ask for it.
class TestFeatures < Minitest::Test
  include UsageSuite

  CHOSEN = ENV.fetch("FERRO_OPTIONS", "").scan(/usage-lib:([^,]+)/).flatten.freeze

  def test_features_name_the_build
    assert_equal CHOSEN, U::FEATURES
    assert_predicate U::FEATURES, :frozen?
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.4.1 src/parse.rs:3660-3676
  #   and :10805-10835

  def test_a_validation_expression_needs_its_feature
    spec = spec(%(name "ex"\nbin "ex"\narg "<port>" validate="int(value) > 0"))
    if U::FEATURES.include?("validation")
      assert_equal "1", U.parse(spec, %w[ex 1]).args.values.first.to_s
      error = assert_raises(U::Miette::Error) { U.parse(spec, %w[ex 0]) }

      assert_includes error.message, "does not satisfy the validation expression"
    else
      error = assert_raises(U::Miette::Error) { U.parse(spec, %w[ex 1]) }

      assert_includes error.message, "requires the `validation` feature"
    end
  end

  def test_choices_from_the_environment_need_their_feature
    unless U::FEATURES.include?("unstable_choices_env")
      refute_respond_to U::SpecChoices.default, :set_env
      refute_respond_to U::SpecChoices.default, :env=
      refute_respond_to U::SpecArgBuilder.new, :choices_env
      assert_nil U::SpecChoices.default.env
      return
    end
    arg = U::SpecArgBuilder.new.name("env").choices_env("DEPLOY_ENVS").required(false).build
    cmd = U::SpecCommandBuilder.new.name("test").arg(arg).build
    spec = U::Spec.from(cmd)
    env = { "DEPLOY_ENVS" => "foo,bar baz" }

    assert_equal "bar", U::Parser.new(spec).with_env(env).parse(%w[test bar]).args.values.first.to_s
    error = assert_raises(U::Miette::Error) { U::Parser.new(spec).with_env(env).parse(%w[test prod]) }

    assert_includes error.message, "Invalid choice for arg env: prod, expected one of foo, bar, baz"
    choices = U::SpecChoices.default
    choices.set_env("X")

    assert_equal "X", choices.env
    choices.env = nil

    assert_nil choices.env
  end

  # SPDX-SnippetEnd
end
