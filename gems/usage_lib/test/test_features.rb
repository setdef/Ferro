# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage-lib's offered features (gems/usage_lib/docs/contributors/design.md,
# "Cargo features"): each test passes in the build it runs in, the default or
# one FERRO_OPTIONS chose, and fails if a feature leaks into a build that did
# not ask for it.
class TestFeatures < Minitest::Test
  include UsageSuite

  CHOSEN = ENV.fetch("FERRO_OPTIONS", "").scan(/usage_lib:([^,]+)/).flatten.freeze

  # The features each build has: usage-lib's defaults, and the ones its
  # option set adds, unless the set leaves the defaults out.
  BUILT = {
    "no-default-features" => [],
    "cli-help" => %w[cli-help],
    "markdown" => %w[markdown cli-help],
    "manpage" => %w[manpage cli-help],
  }.fetch(CHOSEN.first) { %w[docs markdown manpage roff cli-help] + CHOSEN }.freeze

  def test_features_name_the_build
    assert_equal BUILT, U::FEATURES
    assert_predicate U::FEATURES, :frozen?
  end

  # usage builds docs::cli and the error of its template engine with
  # cli-help, and each renderer with its feature (src/lib.rs:45-46,
  # src/docs/mod.rs:5-15, src/error.rs:88-90); a build without one has
  # nothing of it.
  def test_the_renderers_need_their_features
    cli_help = BUILT.include?("cli-help")

    assert_equal cli_help, U.const_defined?(:Docs, false)
    assert_equal cli_help, U::Error::UsageErr.const_defined?(:TeraError, false)
    assert_equal BUILT.include?("markdown"), cli_help && U::Docs.const_defined?(:Markdown, false)
    assert_equal BUILT.include?("manpage"), cli_help && U::Docs.const_defined?(:Manpage, false)
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: the tests of usage-lib 7.6.0 src/parse.rs:3660-3676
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
      refute_respond_to U::SpecChoices, :env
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

  # With the field `env`, the method `env()` is a class method that takes the
  # receiver, as `run` is (src/spec/choices.rs:26-28 and :86-90).
  # The test above shows the build without the field has no such method.
  if U::FEATURES.include?("unstable_choices_env")
    def test_the_env_method_of_choices_is_a_class_method_in_the_build_with_the_field
      choices = U::SpecChoices.default

      assert_nil U::SpecChoices.env(choices)
      choices.env = "X"

      assert_equal "X", U::SpecChoices.env(choices)
      assert_raises(TypeError) { U::SpecChoices.env("X") }
    end
  end

  # SPDX-SnippetEnd
end
