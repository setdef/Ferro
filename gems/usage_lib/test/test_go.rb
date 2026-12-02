# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Go parse tables (usage-lib 7.5.0 src/go/).
class TestGo < Minitest::Test
  include UsageSuite

  G = Ferro::UsageLib::Go

  private def go(kdl)
    G.generate(spec(kdl), G::GoOptions.default)
  end

  # The Meta line of the flag +name+.
  private def entry_of(out, name)
    out.lines.find { |line| line.include?(%(Name: "#{name}", Flag: true)) }.to_s
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.5.0's go, src/go/mod.rs:1920-2185
  #   and src/go/types.rs:111-143

  def test_rich_choices_keep_acceptance_visibility_and_strictness_separate
    entry = entry_of(go(<<~KDL), "color")
      name "ex"
      bin "ex"
      flag "--color <when>" {
          choices ignore_case=#true strict=#false {
              choice "always" {
                  alias "yes"
                  alias "on" hide=#true
              }
              choice "never" hide=#true
          }
      }
    KDL

    assert_includes entry, 'Choices: []string{"always", "yes"}'
    assert_includes entry, 'AcceptedChoices: []string{"always", "never", "yes", "on"}'
    assert_includes entry, "IgnoreCase: true"
    assert_includes entry, "AllowUnknownChoices: true"
  end

  def test_choices_from_a_command_are_left_unchecked_rather_than_run
    entry = entry_of(go(%(name "ex"\nbin "ex"\nflag "--service <name>" {\n    choices "local" run="exit 1"\n}\n)), "service")

    assert_includes entry, 'Choices: []string{"local"}'
    assert_includes entry, "AllowUnknownChoices: true"
  end

  def test_unknown_env_reaches_generated_go_with_every_declared_name
    out = go(<<~KDL)
      name "ex"
      bin "ex"
      unknown_env prefix="EX_" {
          allow "EX_LIBRARY"
      }
      flag "--port <port>" env="EX_PORT" env_fallback="EX_OLD_PORT"
      cmd "serve" {
          flag "--tls" deprecated_env="EX_SSL"
          clause "route" {
              flag "--path <path>" env="EX_ROUTE_PATH"
              arg "<route>"
          }
      }
      cmd "publish" {
          arg "[dir]" env="EX_DIR"
      }
      config {
          prop "jobs" env="EX_JOBS"
      }
    KDL

    assert_includes out, 'const UnknownEnvPrefix = "EX_"'
    assert_includes out,
      'var UnknownEnvKnown = []string{"EX_DIR", "EX_JOBS", "EX_LIBRARY", "EX_OLD_PORT", "EX_PORT", "EX_ROUTE_PATH", "EX_SSL"}'
    assert_includes out, "argv.RefuseUnknownEnv(UnknownEnvPrefix, UnknownEnvKnown, argv.EnvNames())"
    refute_includes go(%(name "ex"\nbin "ex"\nflag "--port <port>" env="EX_PORT"\n)), "UnknownEnv"
  end

  def test_unknown_env_with_a_mount_is_refused
    mounted = spec(%(name "ex"\nbin "ex"\nunknown_env prefix="EX_"\ncmd "plugin" {\n    mount run="ex-plugin --usage"\n}\n))
    error = assert_raises(RuntimeError) { G.generate_with_types(mounted, G::GoOptions.default, {}) }

    assert_includes error.message, "mount"
    plain = spec(%(name "ex"\nbin "ex"\ncmd "plugin" {\n    mount run="ex-plugin --usage"\n}\n))

    assert_kind_of String, G.generate_with_types(plain, G::GoOptions.default, {})
  end

  def test_a_package_that_would_not_compile_is_refused_rather_than_emitted
    %w[mycli mise_tables __].each { |name| assert G.is_valid_package(name), name }
    ["my-pkg", "7zip", "", "range", "_", "init"].each { |name| refute G.is_valid_package(name), name }

    out = G.generate(spec(%(name "ex"\nbin "ex"\n)), G::GoOptions.new(package: "my-pkg"))

    assert_includes out, "package mypkg"
  end

  def test_explicit_types_are_checked
    spec = spec(%(name "ex"\nflag "--timeout <value>"\nflag "-v" count=#true\nflag "--force"\narg "[file]"))
    opts = G::GoOptions.default

    assert_equal G.generate(spec, opts), G.generate_with_types(spec, opts, {})
    %w[FlagMissing FlagV FlagForce CmdRoot].each do |key|
      assert_raises(RuntimeError, key) { G.generate_with_types(spec, opts, { key => G::ValueType::Duration }) }
    end
    out = G.generate_with_types(spec, opts, { "FlagTimeout" => G::ValueType::Duration })

    assert_includes out, "time.Duration"
    assert_includes out, 'argv.Duration("--timeout", values[len(values)-1])'
    refute_includes out, "out.Timeout = ev.Value"
    assert_raises(RuntimeError) { G::ValueType.from_str("typo") }
  end

  # SPDX-SnippetEnd

  def test_value_types_read_their_spellings
    {
"int" => :Int,
"int64" => :Int64,
"uint64" => :Uint64,
"float64" => :Float64,
"bool" => :Bool,
"duration" => :Duration,
}.each do |text, name|
      assert_same G::ValueType.const_get(name), G::ValueType.from_str(text)
    end
    error = assert_raises(RuntimeError) { G::ValueType.from_str("typo") }

    assert_equal 'unknown Go field type "typo"; expected int, int64, uint64, float64, bool, or duration', error.message
    assert_equal "Uint64", G::ValueType::Uint64.debug
  end

  def test_options
    assert_nil G::GoOptions.default.package
    assert_equal "GoOptions { package: None }", G::GoOptions.default.debug
    assert_equal 'GoOptions { package: Some("cli") }', G::GoOptions.new(package: "cli").debug
    assert_includes G.generate(spec(%(bin "ex"\n)), G::GoOptions.new(package: "cli")), "package cli"
  end

  def test_arguments_are_checked
    spec = spec(%(bin "ex"\n))

    assert_raises(TypeError) { G.generate(spec, nil) }
    assert_raises(TypeError) { G.generate(nil, G::GoOptions.default) }
    assert_raises(TypeError) { G.generate_with_types(spec, G::GoOptions.default, []) }
    assert_raises(TypeError) { G.generate_with_types(spec, G::GoOptions.default, { "FlagX" => :duration }) }
    assert_raises(TypeError) { G.is_valid_package(nil) }
  end
end
