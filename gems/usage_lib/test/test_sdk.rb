# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# Client libraries (usage-lib 7.5.0 src/sdk/).
class TestSdk < Minitest::Test
  include UsageSuite

  S = Ferro::UsageLib::Sdk

  private def opts(language, package_name: nil)
    S::SdkOptions.new(language:, package_name:, source_file: "test.usage.kdl")
  end

  private def file(output, name)
    output.files.find { |entry| entry.path == name }&.content || flunk("#{name} should exist")
  end

  private def python(kdl)
    S.generate(spec(kdl), opts(S::SdkLanguage::Python))
  end

  private def typescript(kdl)
    S.generate(spec(kdl), opts(S::SdkLanguage::TypeScript))
  end

  # SPDX-SnippetBegin
  # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetComment: tests of usage-lib 7.5.0's sdk, src/sdk/python/mod.rs:1076-1520
  #   and src/sdk/typescript/types.rs:392-660

  def test_structured_output_client_imports_its_runtime_result_types
    output = python(<<~KDL)
      bin "reporter"
      flag "--json"
      output "text" default=#true
      output "json" framing="json" select="--json"
    KDL

    assert_includes file(output, "client.py"), "CliJsonResult, CliResult, CliRunner, CliStream"
  end

  def test_nested_same_named_commands_get_distinct_exit_code_exports
    types = file(python(<<~KDL), "types.py")
      bin "app"
      cmd "one" { cmd "show" { exit_code 1 "one failed" } }
      cmd "two" { cmd "show" { exit_code 2 "two failed" } }
    KDL

    %w[ONE_SHOW_EXIT_CODES TWO_SHOW_EXIT_CODES OneShowExitCode TwoShowExitCode].each { |name| assert_includes types, name }
  end

  def test_python_hidden_command
    types = file(python(%(bin "app"\ncmd "visible" help="A visible command" {\n    arg "name"\n}\ncmd "secret" hide=#true help="Hidden command" {\n    arg "name"\n}\n)), "types.py")

    assert_includes types, "VisibleArgs"
    refute_includes types, "SecretArgs"
  end

  def test_python_exec_edge_cases
    client = file(python(<<~KDL), "client.py")
      bin "runner"
      flag "-v --verbose" global=#true help="Verbosity"
      arg "input" help="Input file"
      arg "extra" double_dash="automatic" var=#true help="Extra files"
      cmd "run" help="Run a task" {
          example "runner run hello" header="Basic run"
          arg "task" help="Task to run" double_dash="automatic"
      }
      cmd "info" help="Show info" {}
    KDL

    assert_includes client, "double_dash=automatic"
    assert_includes client, "Basic run: runner run hello"
    assert_includes client, "flags: Optional[GlobalFlags] = None"
  end

  def test_python_deep_nesting
    client = file(python(<<~KDL), "client.py")
      bin "app"
      cmd "db" help="Database operations" {
          cmd "migration" help="Migration management" {
              cmd "create" help="Create a new migration" {
                  arg "name"
                  flag "--template <t>" help="Migration template"
              }
          }
      }
    KDL

    ["class Db:", "class Migration:", "class Create:"].each { |name| assert_includes client, name }
  end

  def test_python_package_name_override
    output = S.generate(spec(%(bin "original-cli"\n)), S::SdkOptions.new(S::SdkLanguage::Python, "my_custom_sdk", nil))

    assert_includes file(output, "__init__.py"), "MyCustomSdk"
  end

  def test_choices_from_a_command_are_typed_as_strings
    types = file(typescript(<<~KDL), "types.ts")
      bin "app"
      arg "service" {
          choices "local" run="exit 1"
      }
      flag "--env <env>" {
          choices run="exit 1"
      }
    KDL

    assert_includes types, "service: string;"
    assert_includes types, "env?: string;"
    refute_includes types, "Choice"
  end

  def test_choice_collision
    types = file(typescript(<<~KDL), "types.ts")
      bin "tool"
      cmd "build" help="Build" {
          arg "env" help="Build environment" {
              choices "debug" "release"
          }
      }
      cmd "deploy" help="Deploy" {
          arg "env" help="Deploy environment" {
              choices "staging" "production"
          }
      }
    KDL

    ["BuildEnvChoice", "DeployEnvChoice", '"debug"', '"staging"'].each { |part| assert_includes types, part }
  end

  def test_flags_only_subcommand
    client = file(typescript(%(bin "app"\ncmd "status" help="Show status" {\n    flag "--verbose"\n    flag "--json"\n}\n)), "client.ts")

    assert_includes client, "async exec(flags?: StatusFlags): Promise<CliResult>"
  end

  # SPDX-SnippetEnd

  def test_each_language_writes_its_files
    spec = spec(%(bin "ex"\n))

    assert_equal %w[types.py client.py runtime.py __init__.py], S.generate(spec, opts(S::SdkLanguage::Python)).files.map(&:path)
    assert_equal [Encoding::UTF_8], S.generate(spec, opts(S::SdkLanguage::Python)).files.map { |file| file.path.encoding }.uniq
    assert_equal %w[types.ts client.ts runtime.ts index.ts], S.generate(spec, opts(S::SdkLanguage::TypeScript)).files.map(&:path)
    contents = -> (output) { output.files.map { |file| [file.path, file.content] } }
    assert_equal contents.call(S.generate(spec, opts(S::SdkLanguage::Python))),
      contents.call(S::Python.generate(spec, opts(S::SdkLanguage::TypeScript)))
    assert_equal contents.call(S.generate(spec, opts(S::SdkLanguage::TypeScript))),
      contents.call(S::Typescript.generate(spec, opts(S::SdkLanguage::Python)))
    assert_includes file(S.generate(spec, opts(S::SdkLanguage::TypeScript)), "types.ts"), "test.usage.kdl"
  end

  def test_the_output_is_frozen_and_shareable
    output = python(%(bin "ex"\n))

    assert Ractor.shareable?(output)
  end

  def test_debug
    options = S::SdkOptions.new(S::SdkLanguage::TypeScript, "pkg", nil)
    file = S::SdkFile.new("a.ts", "x")

    assert_equal 'SdkOptions { language: TypeScript, package_name: Some("pkg"), source_file: None }', options.debug
    assert_equal 'SdkFile { path: "a.ts", content: "x" }', file.debug
    assert_equal 'SdkOutput { files: [SdkFile { path: "a.ts", content: "x" }] }', S::SdkOutput.new([file]).debug
    assert_equal "Python", S::SdkLanguage::Python.debug
  end

  def test_arguments_are_checked
    spec = spec(%(bin "ex"\n))

    assert_raises(TypeError) { S.generate(spec, nil) }
    assert_raises(TypeError) { S.generate(spec, S::SdkOptions.new(:python, nil, nil)) }
    assert_raises(TypeError) { S.generate(nil, opts(S::SdkLanguage::Python)) }
    assert_raises(TypeError) { S::Python.generate(spec, S::SdkOptions.new(S::SdkLanguage::Python, 7, nil)) }
  end
end
