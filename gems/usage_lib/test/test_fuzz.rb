# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Random specs and command lines reach no panic in usage
# (gems/usage_lib/docs/contributors/design.md, "The fuzz test"). A caught panic
# raises Ferro::UsageLib::Error, which these tests refuse: usage raises its own
# errors for a bad spec or line, and the gem must refuse first any input usage
# would panic on.
class TestFuzz < Minitest::Test
  include UsageSuite

  # Whether this build has usage's help pages and man pages, which the
  # renders below reach only where it does; each draws its random choices
  # either way, so every build reads the same specs.
  CLI_HELP = U::FEATURES.include?("cli-help")
  MANPAGE = U::FEATURES.include?("manpage")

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

      long = random.rand(2).zero?
      without_panic(text) { U::Docs::Cli.render_help(spec, spec.cmd, long) } if CLI_HELP
      line = random_line(random)
      %i[parse explain explain_refused].each do |mode|
        without_panic([text, line]) { U::Parser.new(spec).with_env({}).without_running_commands.public_send(mode, line) }
      end
      without_panic([text, line]) { U::Parse.parse_partial(spec, line) }
    end
  end

  def test_random_specs_render_with_no_panic
    return refute_includes U::FEATURES, "markdown" unless U::FEATURES.include?("markdown")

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
      section = random.rand(10)
      without_panic(text) { U::Docs::Manpage::ManpageRenderer.new(spec).with_section(section).render } if MANPAGE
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
      # Every Diagnostic method answers, with no panic, for an error usage
      # makes, a KdlError included, which carries its answers.
      without_panic(text) { %i[code severity help url source_code labels related diagnostic_source].each { |name| error.public_send(name) } } if error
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

  # Random words for the builders and writers, among them what usage
  # treats specially: dashes, brackets, an empty word, a NUL.
  private def random_word(random)
    [*WORDS, "", "-", "--", "<x>", "[y]", "a b", "\u0000", "é"].sample(random:)
  end

  def test_specs_built_and_changed_at_random_reach_no_panic
    random = Random.new(31)
    150.times do
      flag = U::SpecFlagBuilder.new.long(random_word(random)).short(%w[a b x].sample(random:))
        .var(random.rand(2).zero?).var_min(random.rand(3)).var_max(random.rand(3))
        .default_value(random_word(random)).require(random_word(random)).negate(random_word(random))
      flag = flag.arg(U::SpecArg.from(random_word(random))) if random.rand(2).zero?
      arg = U::SpecArgBuilder.new.name(random_word(random)).var(random.rand(2).zero?).var_min(random.rand(3))
        .choices([random_word(random), random_word(random)]).double_dash(U::SpecDoubleDashChoices.variants_in_order.sample(random:))
      cmd = U::SpecCommandBuilder.new.name(random_word(random)).alias(random_word(random))
      cmd = cmd.subcommand(U::SpecCommandBuilder.new.name(random_word(random)).build) if random.rand(2).zero?
      built = without_panic(:build) { cmd.flag(flag.build).arg(arg.build).build }
      next unless built

      spec = U::Spec.from(built)
      other = without_panic(:other) { U::Spec.from_str(random_spec(random)) }
      without_panic(:merge) { spec.merge(other) } if other
      changed = spec.cmd.dup
      changed.restart_token = random_word(random)
      changed.subcommand_required = random.rand(2).zero?
      spec.cmd = changed
      spec.restamp
      without_panic(spec.to_s) { U::Spec.from_str(spec.to_s) }
      without_panic(spec.to_s) { U::Docs::Cli.render_help(spec, spec.cmd, true) } if CLI_HELP
      line = random_line(random)
      without_panic([spec.to_s, line]) { U::Parser.new(spec).with_env({}).without_running_commands.explain(line) }
      without_panic(spec.to_s) { spec.resolve_mount_outputs({}) }
    end
  end

  def test_random_config_types_reach_no_panic
    random = Random.new(37)
    alphabet = ["list", "set", "map", "option", "<", ">", ",", "|", " ", "int", "string", "x"]
    500.times do
      text = Array.new(random.rand(1..8)) { alphabet.sample(random:) }.join
      type = without_panic(text) { U::Spec::ConfigType::SpecConfigType.from_str(text) }
      next unless type

      without_panic(text) { [type.to_s, type.simplified, type.is_optional, type.debug] }
    end
  end
end
