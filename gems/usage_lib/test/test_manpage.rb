# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# usage has Docs::Manpage only with manpage; test_features.rb checks that a build
# without it lacks it.
return unless Ferro::UsageLib::FEATURES.include?("manpage")

# A spec's man page (usage-lib 7.5.0 src/docs/manpage/renderer.rs).
class TestManpage < Minitest::Test
  include UsageSuite

  M = Ferro::UsageLib::Docs::Manpage::ManpageRenderer

  private def page(kdl)
    M.new(spec(kdl)).render
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.5.0's docs::manpage,
  #   src/docs/manpage/renderer.rs:747-1151

  def test_the_settings_get_a_section_of_their_own
    page = page(<<~KDL)
      name "hk"
      bin "hk"
      config {
          source "git" name="git config" doc_hint="git config `{key}`"
          file "hk.toml" findup=#true
          prop "jobs" type="uint" default=4 help="Number of parallel jobs" {
              cli "--jobs" "-j"
              env "HK_JOBS"
              source "git" "hk.jobs"
          }
          prop "old" deprecated="Use jobs instead." deprecated_remove_at="2027.12.0" help="Old"
          prop "stash" type="string" help="How to stash" {
              choices {
                  choice "git" help="Use `git stash`"
                  choice "none" help="No stashing"
              }
          }
          prop "secret" hide=#true help="Not in the page"
      }
    KDL

    assert_includes page, ".SH CONFIGURATION"
    assert_includes page, "hk.toml (and in every parent directory)"
    assert_includes page, 'type: uint; default: 4; set with: \-\-jobs, \-j, HK_JOBS, git config hk.jobs'
    assert_includes page, "Deprecated: Use jobs instead. Removed in 2027.12.0."
    assert_includes page, "one of: git, none"
    refute_includes page, "secret"
    refute_includes page, "`"
  end

  def test_the_manpage_groups_settings_by_heading_like_the_page_does
    page = page(<<~KDL)
      name "hk"
      bin "hk"
      config {
          prop "jobs" type="uint" help="How many" help_heading="Performance"
          prop "cache" type="bool" help="Cache things" help_heading="Performance"
          prop "colour" type="bool" help="Colourize"
      }
    KDL
    heading = page.index(".SS Performance")

    assert heading
    assert_operator page.index("colour"), :<, heading
    assert_operator heading, :<, page.index("cache")
    assert_operator heading, :<, page.index("jobs")
  end

  def test_a_cli_with_no_settings_has_no_configuration_section
    refute_includes page(%(name "ex"\nbin "ex"\n)), "CONFIGURATION"
  end

  def test_unresolved_mounts_and_custom_subcommands_reach_manpage_synopses
    [false, true].each do |required|
      page = page(<<~KDL)
        name ex
        bin ex
        subcommand_required ##{required}
        subcommand_value_name ACTION
        mount run=must-not-execute synopsis="[ROOT]…"
        cmd run {
         mount run=must-not-execute synopsis="[TASK] [ARGS]…"
        }
      KDL
      placeholder = required ? "<ACTION>" : "[ACTION]"

      assert_includes page, "\\fBex\\fR #{placeholder} [ROOT]…"
      assert_includes page, '\fBUsage:\fR ex run [TASK] [ARGS]…'
    end
  end

  def test_an_explicit_usage_renders_each_alternative_in_the_synopsis
    page = page(<<~'KDL')
      name "ex"
      bin "ex"
      usage "Usage: ex <COMMAND>\n       ex --print-spec"
      cmd "run"
    KDL

    assert_includes page, '\fBex\fR <COMMAND>'
    assert_includes page, '\fBex\fR \-\-print\-spec'
    refute_includes page, "[COMMAND]"
  end

  def test_clause_fields_reach_subcommand_manpage_sections
    page = page(<<~KDL)
      name "mycli"
      bin "mycli"
      cmd "use" {
          clause tools {
              flag "--postinstall <command>" help="Run after installation"
              arg <tool> help="Tool to install"
          }
      }
    KDL

    assert_includes page, '\fBUsage:\fR mycli use [OPTIONS] [tool]…'
    assert_includes page, '\-\-postinstall'
    assert_includes page, "Run after installation"
    assert_includes page, "Tool to install"
  end

  def test_where_the_files_live_is_documented_even_with_nothing_to_put_in_them
    page = page(<<~KDL)
      name "ex"
      bin "ex"
      config {
          file "/etc/ex/config.toml" scope="system"
          file "ex.toml" findup=#true
      }
    KDL

    assert_includes page, ".SH CONFIGURATION"
    assert_includes page, "ex.toml (and in every parent directory)"
  end

  def test_environment_variables_reach_the_manpage
    page = page(<<~KDL)
      name "ex"
      bin "ex"
      env "EX_HOME" help="Where ex keeps its state"
      env "EX_HIDDEN" hide=#true
      cmd "shell" help="Open a shell" {
          env "SHELL" help="The program to open" default_note="bash"
      }
    KDL

    assert_includes page, ".SH ENVIRONMENT\n.TP\n\\fBEX_HOME\\fR\nWhere ex keeps its state"
    refute_includes page, "EX_HIDDEN"
    assert_includes page, '.SH "EX SHELL"'
    assert_includes page, "\\fBEnvironment:\\fR\n.PP\n.TP\n\\fBSHELL\\fR\nThe program to open [default: bash]"
  end

  def test_basic_manpage
    output = page(<<~KDL)
      name "mycli"
      bin "mycli"
      about "A sample CLI tool"

      flag "-v --verbose" help="Enable verbose output"
      flag "-o --output <file>" help="Output file path"
      arg "<input>" help="Input file to process"
    KDL

    [".TH MYCLI 1", ".SH NAME", ".SH SYNOPSIS", ".SH DESCRIPTION", ".SH OPTIONS", "verbose", "output"].each do |part|
      assert_includes output, part
    end
  end

  def test_package_metadata_reaches_the_manpage
    output = page(<<~KDL)
      name "metadata"
      bin "metadata"
      author "Example Maintainers"
      license "MIT OR Apache-2.0"
      repository "https://example.com/tool"
    KDL

    assert_includes output, ".SH LICENSE"
    assert_includes output, 'MIT OR Apache\-2.0'
    assert_includes output, ".SH SOURCE"
    assert_includes output, "https://example.com/tool"
    assert_includes output, ".SH AUTHOR"
  end

  def test_with_custom_section
    renderer = M.new(spec(%(name "myconfig"\nbin "myconfig"\nabout "A configuration file format"\n))).with_section(5)

    assert_includes renderer.render, ".TH MYCONFIG 5"
  end

  def test_with_subcommands
    output = page(<<~KDL)
      name "git"
      bin "git"
      about "The Git version control system"

      cmd "clone" help="Clone a repository"
      cmd "commit" help="Record changes to the repository"
    KDL

    assert_includes output, ".SH COMMANDS"
    assert_includes output, "clone"
    assert_includes output, "commit"
  end

  def test_arguments_with_only_long_help
    output = page(%(name "mycli"\nbin "mycli"\nabout "A CLI tool"\narg "<input>" help_long="This is a long help text for the input argument"\n))

    assert_includes output, ".SH ARGUMENTS"
    assert_includes output, "<input>"
    assert_includes output, "long help text"
  end

  def test_subcommand_with_only_long_help
    output = page(%(name "mycli"\nbin "mycli"\nabout "A CLI tool"\ncmd "deploy" help_long="This is a detailed deployment command description that should appear in the summary"\n))

    assert_includes output, "deploy"
    assert_includes output, "detailed deployment command"
  end

  def test_subcommand_prefers_long_over_short_help
    output = page(%(name "mycli"\nbin "mycli"\nabout "A CLI tool"\ncmd "test" help="Short help" help_long="Long detailed help that should be preferred"\n))

    assert_includes output, "Long detailed help"
  end

  def test_a_page_carries_an_exit_status_section_and_what_each_command_writes
    page = page(<<~'KDL')
      name "ex"
      bin "ex"
      exit_code 0 "success"
      exit_code 130 "interrupted"
      cmd "check" help="Check the project" {
          flag "--format <FMT>" help="Output format"
          output "human" default=#true help="A table"
          output "json" framing="json" help="One report object" {
              schema "{\"type\": \"object\"}"
          }
          output "jsonl" framing="jsonl"
          select "--format"
          exit_code 1 "a check failed"
      }
    KDL

    assert_includes page, '.SH "EXIT STATUS"'
    assert_includes page, "interrupted"
    assert_includes page, '\fBOutput:\fR'
    assert_includes page, '\fBExit status:\fR'
    assert_includes page, "a check failed"
    assert_includes page, "one document per line as it arrives"
    assert_includes page, "A JSON Schema is declared"
    refute_includes page, '"type": "object"'
  end

  def test_a_command_with_only_outputs_still_gets_a_section
    page = page(<<~KDL)
      name "ex"
      bin "ex"
      cmd "dump" help="Dump state" {
          flag "--json"
          output "text" default=#true
          output "json" framing="json" select="--json"
      }
    KDL

    assert_includes page, '.SH "EX DUMP"'
    assert_includes page, 'selected with \-\-json'
  end

  # SPDX-SnippetEnd

  def test_with_section_changes_the_renderer_and_answers_it
    renderer = M.new(spec(%(name "ex"\nbin "ex"\n)))
    copy = renderer.dup

    assert_same renderer, renderer.with_section(8)
    assert_includes renderer.render, ".TH EX 8"
    assert_includes copy.render, ".TH EX 1"
    assert_raises(RangeError) { renderer.with_section(256) }
    assert_raises(TypeError) { M.new(nil) }
  end

  def test_a_frozen_renderer_renders_and_refuses_changes
    renderer = M.new(spec(%(name "ex"\nbin "ex"\n))).freeze

    assert_raises(FrozenError) { renderer.with_section(5) }
    assert_includes renderer.render, ".TH EX 1"
    assert_predicate renderer.clone, :frozen?
    refute_predicate renderer.dup, :frozen?
    assert Ractor.shareable?(renderer)
  end

  def test_an_unfrozen_renderer_reaches_another_ractor_as_its_own_copy
    result = run_ractor_script(<<~RUBY)
      spec = Ferro::UsageLib::Spec.from_str(%(name "ex"\nbin "ex"\n))
      renderer = Ferro::UsageLib::Docs::Manpage::ManpageRenderer.new(spec).with_section(5)
      [Ractor.new(renderer) { |copy| copy.with_section(8).render }.value, renderer.render]
    RUBY

    assert_includes result.first, ".TH EX 8"
    assert_includes result.last, ".TH EX 5"
    assert_raises(NoMethodError) { M.allocate }
  end

  def test_debug
    assert_includes M.new(spec(%(name "ex"\nbin "ex"\n))).with_section(7).debug, "section: 7"
  end
end
