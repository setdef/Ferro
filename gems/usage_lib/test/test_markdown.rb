# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage has Docs::Markdown only with markdown; test_features.rb checks that a build
# without it lacks it.
return unless Ferro::UsageLib::FEATURES.include?("markdown")

# A spec's reference in Markdown (usage-lib 7.4.1 src/docs/markdown/).
class TestMarkdown < Minitest::Test
  include UsageSuite

  D = Ferro::UsageLib::Docs::Markdown
  R = D::MarkdownRenderer

  KITCHEN_SINK = File.read(File.join(UsageSuite::FIXTURES, "kitchen_sink.usage.kdl"))

  # The rendered page +page+, compared with an insta inline snapshot.
  private def assert_snapshot(expected, page)
    assert_equal dedent(expected).strip, page.strip
  end

  private def kitchen_sink
    spec(KITCHEN_SINK)
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.4.1's docs::markdown,
  #   src/docs/markdown/arg.rs:19-25, flag.rs:19-25, spec.rs:51-229,
  #   cmd.rs:37-395, config.rs:25-246, and renderer.rs:441-633

  def test_render_markdown_arg
    spec = spec(%(arg "arg1" help="arg1 description"))

    assert_snapshot "- **`<arg1>`** — arg1 description", R.new(spec).render_arg(spec.cmd.args[0])
  end

  def test_render_markdown_flag
    spec = spec(%(flag "--flag1" help="flag1 description"))
    renderer = R.new(spec).with_indented_blocks_to_code_fences(true)

    assert_snapshot "- **`--flag1`** — flag1 description", renderer.render_flag(spec.cmd.flags[0])
  end

  GO_SPEC = %(name "v"\nbin "v"\ncmd "go" help="Go" long_help="Goes.\\n\\n    v go --now\\n\\nOk."\n)

  def test_a_command_s_long_help_gets_the_rendering_options_it_was_asked_for
    with_fences = R.new(spec(GO_SPEC)).with_indented_blocks_to_code_fences(true).render_spec

    assert_includes with_fences, "```\nv go --now\n```"
    without = R.new(spec(GO_SPEC)).render_spec

    refute_includes without, "```"
    assert_includes without, "    v go --now"
  end

  def test_the_former_builder_name_still_works
    page = R.new(spec(GO_SPEC)).with_replace_pre_with_code_fences(true).render_spec

    assert_includes page, "```\nv go --now\n```"
  end

  def test_an_option_set_after_a_render_still_takes_effect
    renderer = R.new(spec(GO_SPEC))

    refute_includes renderer.render_spec, "```"
    assert_includes renderer.with_indented_blocks_to_code_fences(true).render_spec, "```\nv go --now\n```"
  end

  def test_render_markdown_spec
    assert_snapshot <<~MD, R.new(kitchen_sink).render_spec
      # `mycli`

      - **Usage:** `mycli [FLAGS] <ARGS>… [SUBCOMMAND]`

      ## Arguments
      - **`<arg1>`** — arg1 description
      - **`[arg2]`** — arg2 description

        **Choices:** `choice1`, `choice2`, `choice3`

        **Default:** `default value`
      - **`<arg3>`** — arg3 long description
      - **`<argrest>…`**
      - **`[with-default]`**

        **Default:** `default value`

      ## Flags
      - **`--flag1`** — flag1 description
      - **`--flag2`** — flag2 long description

        includes a code block:

            $ echo hello world
            hello world

            more code

        Examples:

            # run with no arguments to use the interactive selector
            $ mise use

            # set the current version of node to 20.x in mise.toml of current directory
            # will write the fuzzy version (e.g.: 20)

        some docs

            $ echo hello world
            hello world
      - **`--flag3`** — flag3 description
      - **`--with-default`**

        **Default:** `default value`
      - **`--shell <shell>`**

        **Choices:** `bash`, `zsh`, `fish`

      ## `mycli plugin`

      - **Usage:** `mycli plugin [SUBCOMMAND]`
      - **Source code:** [`src/cli/plugin.rs`](https://github.com/jdx/mise/blob/main/src/cli/plugin.rs)

      ## `mycli plugin install`

      - **Usage:** `mycli plugin install [FLAGS] <plugin> <version>`
      - **Source code:** [`src/cli/plugin/install.rs`](https://github.com/jdx/mise/blob/main/src/cli/plugin/install.rs)

      install a plugin

      ### Arguments
      - **`<plugin>`**
      - **`<version>`**

      ### Flags
      - **`-g --global`**
      - **`-d --dir <dir>`**
      - **`-f --force`**
    MD
  end

  def test_hidden_commands_are_omitted_from_single_file_markdown
    output = R.new(spec(<<~KDL)).render_spec
      name "mycli"
      bin "mycli"
      cmd "visible" help="A documented command"
      cmd "setup" hide=#true help="An internal command"
    KDL

    assert_includes output, "## `mycli visible`"
    refute_includes output, "mycli setup"
    refute_includes output, "An internal command"
  end

  def test_package_metadata_reaches_markdown
    output = R.new(spec(<<~KDL)).render_spec
      name "metadata"
      bin "metadata"
      author "Example Maintainers"
      license "MIT OR Apache-2.0"
      repository "https://example.com/tool"
    KDL

    assert_includes output, "**Author:** Example Maintainers"
    assert_includes output, "**License:** MIT OR Apache-2.0"
    assert_includes output, "**Repository:** https://example.com/tool"
  end

  def test_render_markdown_cmd
    sink = kitchen_sink
    renderer = R.new(sink).with_multi(true).with_indented_blocks_to_code_fences(true)
    page = renderer.render_cmd(sink.cmd)

    assert page.start_with?("# `mycli`\n\n- **Usage:** `mycli [FLAGS] <ARGS>… [SUBCOMMAND]`\n"), page
    assert_includes page, <<~MD
      - **`--flag2`** — flag2 long description

        includes a code block:

        ```
        $ echo hello world
        hello world

        more code
        ```
    MD
    assert page.strip.end_with?("## Subcommands\n\n- [`mycli plugin [SUBCOMMAND]`](/plugin.md)"), page
  end

  def test_render_markdown_cmd_effect
    spec = spec(<<~KDL)
      name "mise"
      bin "mise"
      cmd "ls" effect="read" help="List installed tools"
      cmd "use" effect="write" help="Install a tool"
      cmd "uninstall" effect="destructive" help="Remove a tool"
      cmd "version" help="Show the version"
    KDL
    renderer = R.new(spec).with_multi(true)
    rendered = spec.cmd.subcommands.values.map { |cmd| renderer.render_cmd(cmd) }.join("\n\n")

    assert_snapshot <<~MD, rendered
      # `mise ls`

      - **Usage:** `mise ls`
      - **Effect:** read-only

      List installed tools

      # `mise use`

      - **Usage:** `mise use`
      - **Effect:** modifies state

      Install a tool

      # `mise uninstall`

      - **Usage:** `mise uninstall`
      - **Effect:** destructive — may delete or irreversibly overwrite

      Remove a tool

      # `mise version`

      - **Usage:** `mise version`

      Show the version
    MD
  end

  def test_clause_fields_are_documented_like_the_arguments_users_type
    spec = spec(<<~KDL)
      bin "mycli"
      cmd "use" {
          clause tools {
              flag "--postinstall <command>" help="Run after installation"
              arg <tool> help="Tool to install"
          }
      }
    KDL
    rendered = R.new(spec).with_multi(true).render_cmd(spec.cmd.subcommands.fetch("use"))

    assert_includes rendered, "## Arguments"
    assert_includes rendered, "**`<tool>`** — Tool to install"
    assert_includes rendered, "## Flags"
    assert_includes rendered, "**`--postinstall <command>`** — Run after installation"
  end

  def test_render_markdown_groups_by_heading
    spec = spec(<<~KDL)
      bin "mycli"
      flag "--verbose" help="Verbose output"
      flag "--filter <pattern>" help="Only matching" help_heading="Filtering"
      flag "--hidden-one" help="Not shown" help_heading="Filtering" hide=#true
      arg "<file>" help="The file"
      arg "<mode>" help="How to run" help_heading="Behaviour"
    KDL

    assert_snapshot <<~MD, R.new(spec).with_multi(true).render_cmd(spec.cmd)
      # `mycli`

      - **Usage:** `mycli [--verbose] [--filter <pattern>] <file> <mode>`

      ## Arguments
      - **`<file>`** — The file

      ## Behaviour
      - **`<mode>`** — How to run

      ## Flags
      - **`--verbose`** — Verbose output

      ## Filtering
      - **`--filter <pattern>`** — Only matching
    MD
  end

  def test_generated_reference_separates_visible_flag_aliases
    spec = spec(%(bin "mycli"\nflag "-t -f --tail --follow" help="Follow output"\n))
    rendered = R.new(spec).with_multi(true).render_cmd(spec.cmd)

    assert_includes rendered, "- **`-t --tail`**"
    assert_includes rendered, "**Aliases:** `-f`, `--follow`"
    refute_includes rendered, "**`-t -f --tail --follow`**"
  end

  def test_render_markdown_cmd_envs
    spec = spec(<<~KDL)
      name "ex"
      bin "ex"
      cmd "shell" help="Open a shell" {
          env "SHELL" help="The program to open" default_note="bash"
          env "EX_OLD_SHELL" help="Old name" deprecated="Use SHELL"
          env "EX_SECRET" hide=#true
      }
      cmd "version" help="Show the version"
    KDL
    {
      D::MarkdownTheme::Compact =>
        "## Environment\n\n- **`SHELL`** (default: bash) \u2014 The program to open\n" \
        "- **`EX_OLD_SHELL`** \u2014 **Deprecated:** Use SHELL \u2014 Old name",
      D::MarkdownTheme::Detailed =>
        "## Environment\n\n### `SHELL`\n\nThe program to open\n\n**Default:** bash\n\n" \
        "### `EX_OLD_SHELL`\n\n**Deprecated:** Use SHELL\n\nOld name",
    }.each do |theme, expected|
      renderer = R.new(spec).with_multi(true).with_theme(theme)
      shell = renderer.render_cmd(spec.cmd.subcommands.fetch("shell"))

      assert_includes shell, expected
      refute_includes shell, "EX_SECRET"
      refute_includes renderer.render_cmd(spec.cmd.subcommands.fetch("version")), "Environment"
    end
  end

  def test_render_markdown_cmd_env_long_help
    spec = spec(<<~KDL)
      name "ex"
      bin "ex"
      cmd "run" help="Run" {
          env "TOOL_HOME" long_help="Where sessions are stored"
          env "EX_BOTH" help="Short" long_help="Longer text"
      }
    KDL
    [D::MarkdownTheme::Compact, D::MarkdownTheme::Detailed].each do |theme|
      run = R.new(spec).with_multi(true).with_theme(theme).render_cmd(spec.cmd.subcommands.fetch("run"))

      assert_includes run, "Where sessions are stored"
      assert_includes run, "Longer text"
      refute_includes run, "Short"
    end
  end

  def test_render_markdown_cmd_env_notes_stay_out_of_a_closing_fence
    spec = spec(<<~'KDL')
      name "ex"
      bin "ex"
      cmd "run" help="Run" {
          env "TOOL_HOME" default_note="~/.tool" deprecated="Use EX_HOME" long_help="Where sessions live:\n\n```sh\nexport TOOL_HOME=/srv\n```"
      }
    KDL
    run = R.new(spec).with_multi(true).with_theme(D::MarkdownTheme::Compact).render_cmd(spec.cmd.subcommands.fetch("run"))
    after_fence = run.split("```").last

    refute_includes after_fence, "default"
    refute_includes after_fence, "Deprecated"
    assert_includes run, "- **`TOOL_HOME`** (default: ~/.tool) \u2014 **Deprecated:** Use EX_HOME \u2014 "
  end

  def test_render_markdown_cmd_env_note_on_several_lines_gets_its_own_paragraph
    spec = spec(<<~'KDL')
      name "ex"
      bin "ex"
      cmd "run" help="Run" {
          env "TOOL_HOME" help="Sessions" default_note="Computed:\n\n```sh\necho ~/.tool\n```"
      }
    KDL
    run = R.new(spec).with_multi(true).with_theme(D::MarkdownTheme::Compact).render_cmd(spec.cmd.subcommands.fetch("run"))

    assert_includes run, "- **`TOOL_HOME`** \u2014 Sessions\n\n  **Default:** Computed:"
    refute_includes run, "```)"
    run.lines.select { |line| line.lstrip.start_with?("```") }.each do |line|
      assert_includes ["```", "```sh"], line.strip, run
    end
  end

  def test_render_markdown_cmd_outputs_and_exit_codes
    spec = spec(<<~KDL)
      name "ex"
      bin "ex"
      exit_code 0 "success"
      exit_code 130 "interrupted | terminated"
      cmd "check" help="Check the project" {
          flag "--format <FMT>" help="Output format"
          output "human" default=#true help="A table"
          output "jsonl" framing="jsonl" help="One event per line"
          select "--format"
          exit_code 1 "a check failed"
      }
      cmd "version" help="Show the version"
    KDL
    renderer = R.new(spec).with_multi(true)
    rendered = spec.cmd.subcommands.values.map { |cmd| renderer.render_cmd(cmd) }.join("\n\n")

    assert_includes rendered, "## Output Formats"
    assert_includes rendered, "- **`human`** (default)"
    assert_includes rendered, "**Select:** `--format jsonl`"
    assert_includes rendered, "one document per line, read as it arrives"
    assert_includes rendered, "| `1` | a check failed |"
    assert_includes rendered, '| `130` | interrupted \| terminated |'
    version = renderer.render_cmd(spec.cmd.subcommands.fetch("version"))

    refute_includes version, "## Output Formats"
    assert_includes version, "| `0` | success |"
  end

  def test_compact_output_formats_collapse_only_long_catalogs
    short = R.new(spec(%(name "short"\noutput "text"\noutput "json" framing="json"\n))).render_spec

    assert_includes short, "## Output Formats"
    refute_includes short, "<details>"
    long = spec(<<~KDL)
      name "long"
      output "text"
      output "json" framing="json"
      output "jsonl" framing="jsonl"
      output "xml"
      output "yaml"
      output "csv"
    KDL
    compact = R.new(long).render_spec

    assert_includes compact, "<summary>6 available formats</summary>"
    assert_includes compact, "- **`csv`**"
    detailed = R.new(long).with_theme(D::MarkdownTheme::Detailed).render_spec

    assert_includes detailed, "## Output Formats"
    refute_includes detailed, "<details>"
  end

  private def config_page(kdl)
    R.new(spec(kdl)).with_indented_blocks_to_code_fences(true).render_config
  end

  def test_a_cli_with_no_settings_renders_nothing
    assert_equal "", config_page(%(name "ex"\nbin "ex"\n))
  end

  def test_explicit_optionality_and_aliases_are_documented
    page = config_page(<<~KDL)
      name "ex"
      bin "ex"
      config {
          prop "jobs" type="uint" optional=#false {
              alias "parallelism" "threads"
          }
      }
    KDL

    assert_includes page, "**Aliases:** `parallelism`, `threads`"
    assert_includes page, "**Optional:** false"
  end

  def test_the_index_links_the_settings_page_beside_it
    with_settings = R.new(spec(%(name "ex"\nbin "ex"\nconfig {\n    prop "jobs" type="uint"\n}\ncmd "run" help="Run"\n)))

    assert_includes with_settings.render_index, "[Settings](/#{with_settings.config_page})"
    collides = R.new(spec(%(name "ex"\nbin "ex"\nconfig {\n    prop "jobs" type="uint"\n}\ncmd "settings" help="x"\n)))

    assert_equal "configuration.md", collides.config_page
    assert_nil collides.config_page_collision
    clash = R.new(spec(%(name "ex"\nbin "ex"\nconfig {\n    prop "jobs" type="uint"\n}\ncmd "configuration" help="x"\n)))

    assert_equal "configuration", clash.config_page_collision
    without = R.new(spec(%(name "ex"\nbin "ex"\ncmd "run" help="Run"\n)))

    refute_includes without.render_index, "[Settings](/#{without.config_page}"
  end

  def test_a_block_of_only_files_reaches_every_output
    renderer = R.new(spec(<<~KDL))
      name "ex"
      bin "ex"
      config {
          file "/etc/ex/config.toml" scope="system"
          file "ex.toml" findup=#true
      }
    KDL

    assert_includes renderer.render_config, "ex.toml"
    assert_includes renderer.render_spec, "ex.toml"
  end

  def test_legacy_examples_with_markdown_separation_form_one_code_block
    spec = spec(%(bin "ex"\ncmd "settings" long_help="Examples:\\n\\n    # first\\n    ex first\\n"\n))
    page = R.new(spec).with_indented_blocks_to_code_fences(true).render_cmd(spec.cmd.subcommands.fetch("settings"))

    assert_includes page, "Examples:\n\n```\n# first\nex first\n```"
  end

  def test_visible_children_get_a_heading_and_index_has_one_synopsis
    spec = spec(%(bin ex\ncmd a hide=#true\ncmd b\n))
    hidden = spec(%(bin ex\ncmd a hide=#true\n))
    [D::MarkdownTheme::Compact, D::MarkdownTheme::Detailed].each do |theme|
      renderer = R.new(spec).with_theme(theme).with_multi(true)

      assert_includes renderer.render_cmd(spec.cmd), "## Subcommands"
      assert_equal 1, renderer.render_index.scan("**Usage:**").size
      refute_includes R.new(hidden).with_theme(theme).with_multi(true).render_cmd(hidden.cmd), "## Subcommands"
    end
  end

  def test_page_links_follow_extension_without_renaming_files
    spec = spec(%(bin ex\ncmd go\nconfig {\n prop jobs type="uint"\n}\n))
    [".md", ".html", ""].each do |extension|
      renderer = R.new(spec).with_url_prefix("/cli").with_link_extension(extension)
      index = renderer.render_index

      assert_includes index, "(/cli/go#{extension})"
      assert_includes index, "(/cli/configuration#{extension})"
      assert_equal "configuration.md", renderer.config_page
      assert_equal extension, renderer.with_template(D::MarkdownTemplate::Index, "{{ link_extension }}").render_index
    end
  end

  def test_one_template_can_be_replaced_without_copying_its_includes
    page = R.new(spec(%(bin "ex"\nflag "--force" help="Do it anyway"\n)))
      .with_template(D::MarkdownTemplate::Spec,
        %(# Custom {{ spec.bin }}\n{% set cmd = spec.cmd %}\n{% include "cmd_template.md.tera" %}))
      .render_spec

    assert page.start_with?("# Custom ex\n"), page
    assert_includes page, "- **`--force`**"
  end

  def test_the_last_replacement_of_a_template_wins
    page = R.new(spec(%(bin "ex"\n)))
      .with_template(D::MarkdownTemplate::Spec, "{{")
      .with_template(D::MarkdownTemplate::Spec, "second")
      .render_spec

    assert_equal "second", page
  end

  def test_a_bad_custom_template_is_a_render_error
    renderer = R.new(spec(%(bin "ex"\n))).with_template(D::MarkdownTemplate::Spec, "{{")
    error = assert_raises(U::Error::UsageErr::TeraError) { renderer.render_spec }

    assert_includes error.message, "template"
  end

  def test_the_detailed_theme_keeps_addressable_entry_headings
    page = R.new(spec(%(bin "ex"\nflag "--force" help="Do it anyway"\n))).with_theme(D::MarkdownTheme::Detailed).render_spec

    assert_includes page, "### `--force`"
  end

  def test_entry_template_overrides_apply_to_the_compact_theme
    page = R.new(spec(%(bin "ex"\narg "<file>"\nflag "--force"\n)))
      .with_template(D::MarkdownTemplate::Argument, "argument: {{ arg.usage }}")
      .with_template(D::MarkdownTemplate::Flag, "flag: {{ flag.usage }}")
      .render_spec

    assert_includes page, "argument: <file>"
    assert_includes page, "flag: --force"
  end

  # SPDX-SnippetEnd

  def test_html_encoding_and_header_level
    spec = spec(%(bin "ex"\ncmd "go" help="Takes <path>"\n))
    encoded = R.new(spec).render_spec
    plain = R.new(spec).with_html_encode(false).with_header_level(2).render_spec

    assert_includes encoded, "Takes &lt;path>"
    assert_includes plain, "Takes <path>"
    assert plain.start_with?("## `ex`"), plain
  end

  def test_with_methods_change_the_renderer_and_answer_it
    renderer = R.new(spec(GO_SPEC))

    assert_same renderer, renderer.with_multi(false)
    assert_same renderer, renderer.with_header_level(1)
    copy = renderer.dup.with_indented_blocks_to_code_fences(true)

    refute_includes renderer.render_spec, "```"
    assert_includes copy.render_spec, "```"
  end

  def test_a_frozen_renderer_renders_and_refuses_changes
    renderer = R.new(spec(GO_SPEC)).freeze

    assert_raises(FrozenError) { renderer.with_multi(true) }
    assert_includes renderer.render_spec, "v go --now"
    assert_predicate renderer.clone, :frozen?
    refute_predicate renderer.clone(freeze: false), :frozen?
    refute_predicate renderer.dup, :frozen?
    assert Ractor.shareable?(renderer)
  end

  def test_arguments_are_checked
    renderer = R.new(spec(GO_SPEC))

    assert_raises(TypeError) { R.new("bin ex") }
    assert_raises(TypeError) { renderer.with_multi("yes") }
    assert_raises(TypeError) { renderer.with_theme(:detailed) }
    assert_raises(TypeError) { renderer.with_template("Spec", "x") }
    assert_raises(TypeError) { renderer.with_url_prefix(7) }
    assert_raises(RangeError) { renderer.with_header_level(-1) }
    assert_raises(TypeError) { renderer.render_cmd(spec(GO_SPEC)) }
    assert_raises(TypeError) { renderer.render_arg(nil) }
    assert_raises(TypeError) { renderer.render_flag(nil) }
  end

  def test_enums
    assert_equal D::MarkdownTheme::Compact, D::MarkdownTheme.default
    assert_equal "Detailed", D::MarkdownTheme::Detailed.debug
    assert_equal "Command", D::MarkdownTemplate::Command.debug
    assert_equal %i[Spec Index Command Argument Flag Config], D::MarkdownTemplate.variants_in_order.map { |v| v.name.to_sym }
    assert_same D::MarkdownTemplate::Flag, D::MarkdownTemplate::Flag.dup
    assert_raises(NoMethodError) { D::MarkdownTheme.new }
  end

  def test_debug
    debug = R.new(spec(%(bin "ex"\n))).with_header_level(3).debug

    assert debug.start_with?("MarkdownRenderer {"), debug
    assert_includes debug, "header_level: 3"
  end

  # A template can loop for as long as it likes, so a render runs without
  # the GVL: the ticker runs only if the render released it, and a render
  # holding it would leave the ticker at 0.
  def test_rendering_lets_other_threads_run
    loops = "{% for i in range(end=100000) %}{% for j in range(end=200) %}{% endfor %}{% endfor %}"
    renderer = R.new(spec(%(bin "ex"\n))).with_template(D::MarkdownTemplate::Spec, loops)
    ticks = 0
    ticker = Thread.new { loop { ticks += 1; sleep 0.01 } }
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    renderer.render_spec
    took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    ticker.kill

    assert_operator ticks, :>, 5, "another thread ran #{ticks} times during a #{took.round(2)} s render"
  end

  # usage reads each of these values as text with as_str().unwrap()
  # (src/docs/markdown/renderer.rs:319, :330; src/docs/markdown/tera.rs:21,
  # :141). Only Tera's evaluation finds a value that is not, so the panic
  # is caught, not refused first.
  def test_a_template_that_hands_usage_no_string_is_a_caught_panic
    [
      "{{ spec.cmd | escape_md }}",
      "{{ 1 | escape_md_indented }}",
      "{{ 1 | repeat(count=2) }}",
      %({{ source_code_link(spec={"source_code_link_template": "x"}, cmd={"full_cmd": [1]}) }}),
    ].each do |template|
      renderer = R.new(spec(%(bin "ex"\n))).with_template(D::MarkdownTemplate::Spec, template)
      error = assert_raises(U::Error, template) { renderer.render_spec }

      assert_equal "usage panicked: called `Option::unwrap()` on a `None` value", error.message, template
    end
  end
end
