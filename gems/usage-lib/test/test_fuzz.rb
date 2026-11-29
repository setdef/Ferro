# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Random specs and command lines reach no panic in usage (plan 025,
# decision 13). A caught panic raises Ferro::Usage::Error, which these
# tests refuse: usage raises its own errors for a bad spec or line, and the
# gem must refuse first any input usage would panic on.
class TestFuzz < Minitest::Test
  include UsageSuite

  # Pieces of specs, from the KDL usage reads, put together at random.
  PIECES = [
    'flag "-f --force"',
    'flag "--os <os>" var=#true',
    'flag "-j <n>"',
    'flag "--json"',
    'flag "--color" negate="--no-color"',
    'flag "--old" deprecated="no"',
    'arg "<src>"',
    'arg "[rest]..."',
    'arg "[x]" default="a"',
    'arg "<a> [b]"',
    'unknown_flags "error"',
    'cmd "run" { arg "<task>" }',
    'cmd "sub" subcommand_required=#true { cmd "x" }',
    'flag "--tags <t>..." delimiter=","',
    'arg "<pick>" { choices "a" "b" }',
    'group "g" "--json" "--os" required=#true',
    'flag "-o --out <dir>" requires="--json"',
    'bin "ex"',
    'version "1.0"',
    "flag {",
    '"',
    "cmd",
    'flag "--x" env="X"',
    'arg "<é>"',
    'flag "-ü"',
    "\u0000",
    'flag "--"',
    'arg "<a>..." var_min=#3',
    'flag "--y" count=#true',
  ].freeze

  # Words a command line might hold.
  WORDS = %w[
    run
    sub
    x
    -f
    --force
    --os
    linux
    -j8
    -j
    --json
    --json=1
    --color
    --no-color
    --
    a
    b
    --tags
    a,b
    -o
    d
    :::
    -
    -fj
    --unknown
    é
    -ü
    --old
    --x=1
    --help
    -h
    --version
    -V
].freeze

  private def random_spec(random)
    Array.new(random.rand(1..6)) { PIECES.sample(random:) }.join("\n")
  end

  private def random_line(random)
    ["ex", *Array.new(random.rand(0..6)) { WORDS.sample(random:) }]
  end

  # Runs +block+, which may raise any of usage's errors, and fails on the
  # gem's base Error, which only a caught panic raises.
  private def without_panic(input)
    yield
  rescue U::Error => e
    flunk "#{e.message} for #{input.inspect}"
  rescue U::Error::UsageErr, U::Miette::Error, U::Parse::Refused, U::Error::EnumParseError, EncodingError
    nil
  end

  def test_random_specs_and_lines_reach_no_panic
    random = Random.new(25)
    300.times do
      text = random_spec(random)
      spec = without_panic(text) { U::Spec.from_str(text) }
      next unless spec

      without_panic(text) { U::Docs::Cli.render_help(spec, spec.cmd, random.rand(2).zero?) }
      line = random_line(random)
      %i[parse explain explain_refused].each do |mode|
        without_panic([text, line]) { U::Parser.new(spec).with_env({}).without_running_commands.public_send(mode, line) }
      end
      without_panic([text, line]) { U::Parse.parse_partial(spec, line) }
    end
  end

  def test_random_specs_render_with_no_panic
    random = Random.new(28)
    themes = U::Docs::Markdown::MarkdownTheme.variants_in_order
    200.times do
      text = random_spec(random)
      spec = without_panic(text) { U::Spec.from_str(text) }
      next unless spec

      renderer = U::Docs::Markdown::MarkdownRenderer.new(spec).with_multi(random.rand(2).zero?)
        .with_theme(themes.sample(random:)).with_indented_blocks_to_code_fences(random.rand(2).zero?)
      %i[render_spec render_index render_config].each { |page| without_panic(text) { renderer.public_send(page) } }
      without_panic(text) { renderer.render_cmd(spec.cmd) }
      spec.cmd.flags.each { |flag| without_panic(text) { renderer.render_flag(flag) } }
      spec.cmd.args.each { |arg| without_panic(text) { renderer.render_arg(arg) } }
      without_panic(text) { renderer.config_page_collision }
      without_panic(text) { U::Docs::Manpage::ManpageRenderer.new(spec).with_section(random.rand(10)).render }
    end
  end

  def test_random_specs_generate_with_no_panic
    random = Random.new(29)
    languages = U::Sdk::SdkLanguage.variants_in_order
    200.times do
      text = random_spec(random)
      spec = without_panic(text) { U::Spec.from_str(text) }
      next unless spec

      %w[bash fish zsh nu powershell].each do |shell|
        options = U::Complete::CompleteOptions.new(usage_bin: "usage", shell:, bin: "ex", cache_key: nil, spec:,
          usage_cmd: nil, source_file: nil)
        without_panic(text) { U::Complete.complete(options) }
      end
      options = U::Sdk::SdkOptions.new(languages.sample(random:), nil, nil)
      without_panic(text) { U::Sdk.generate(spec, options) }
      without_panic(text) { U::Go.generate(spec, U::Go::GoOptions.default) }
      without_panic(text) { refused(RuntimeError) { U::Go.generate_with_types(spec, U::Go::GoOptions.default, {}) } }
    end
  end

  def test_random_help_templates_reach_no_panic
    random = Random.new(26)
    pieces = ["{{", "}}", "{$", "{/$}", "{$$", "{/$$}", "}", "usage", "about", " ", "\n", "red", "+", "bold", "é", "\u0000"]
    500.times do
      text = Array.new(random.rand(1..10)) { pieces.sample(random:) }.join
      without_panic(text) { U::HelpTemplate.is_set(text) }
      without_panic(text) { refused(RuntimeError) { U::HelpTemplate.check(text) } }
      without_panic(text) { refused(RuntimeError) { U::HelpTemplate.check_style(text) } }
      without_panic(text) { U::HelpTemplate.substitute(text) { |name| name.empty? ? nil : "#{name}\n\n" } }
    end
  end

  def test_errors_of_random_specs_wrap_with_no_panic
    random = Random.new(27)
    200.times do
      text = random_spec(random)
      error = without_panic(text) { refused(U::Error::UsageErr) { U::Spec.from_str(text) && nil } }
      # A KdlError holds no Rust value for its diagnostic, so its debug
      # raises TypeError.
      without_panic(text) { refused(TypeError) { U::Miette::Error.from(error).debug } } if error
    end
  end

  # Runs +block+, answering the +klass+ it raises, or +nil+.
  private def refused(klass)
    yield
    nil
  rescue klass => e
    e
  end

  def test_random_flag_and_arg_forms_reach_no_panic
    random = Random.new(7)
    alphabet = ["-", "--", "<", ">", "[", "]", "...", " ", "a", "é", "=", "|", ":", "\u0000"]
    500.times do
      text = Array.new(random.rand(1..8)) { alphabet.sample(random:) }.join
      without_panic(text) { U::SpecFlag.from_str(text) }
      without_panic(text) { U::SpecArg.from_str(text) }
      without_panic(text) { U::SpecArg.from(text) }
    end
  end
end
