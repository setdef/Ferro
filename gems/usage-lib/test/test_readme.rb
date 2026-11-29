# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The README's examples say what the gem does.
class TestReadme < Minitest::Test
  include UsageSuite

  README = File.read(File.join(UsageSuite::ROOT, "README.rdoc"))

  GREET = <<~KDL
    bin "greet"
    about "Print a greeting"
    flag "-n --name <name>" help="Whom to greet" default="world"
    flag "--loud" help="Shout it"
  KDL

  def test_the_first_example
    spec = spec(GREET)
    output = U::Parser.new(spec).parse(%w[greet --loud])

    assert_equal({ "loud" => "true", "name" => "world" }, output.flags.to_h { |flag, value| [flag.name, value.to_s] })
    help = U::Docs::Cli.render_help(spec, spec.cmd, false)
    printed = README[/^prints\n\n((?:  .*\n|\n)+?)--\n/, 1].gsub(/^  /, "").sub(/\n+\z/, "\n")

    assert_equal help, printed
  end

  def test_the_explain_example
    spec = spec(<<~KDL)
      bin "mycli"
      unknown_flags "error"
      cmd "watch" {
        arg "<run>"
        flag "--json"
      }
    KDL
    output = U::Parser.new(spec).explain(%w[mycli watch])

    assert_equal ["Missing required arg: <run>"], output.errors.map(&:message)
    assert_pattern { output.errors.first => U::Error::UsageErr::MissingArg["run"] }
    error = assert_raises(U::Miette::Error) { U::Parser.new(spec).explain(%w[mycli watch --jsn]) }

    assert_equal "--jsn", error.downcast_ref(U::Error::UsageErr::InvalidFlag).token
  end

  def test_the_change_example
    spec = spec(%(bin "mycli"))
    spec.about = "Does things"
    cmd = spec.cmd.dup
    cmd.help = "Does things"
    spec.cmd = cmd

    assert_equal "Does things", spec.cmd.help
    assert_raises(FrozenError) { spec.cmd.help = "lost" }
    assert_includes README, %(  spec.cmd.help = "lost" # raises FrozenError)
  end

  def test_the_macros_example
    flag = U.spec_flag("--output", arg: "<file>", help: "Output file")
    cmd = U.spec_cmd("install", aliases: U.aliases("i", "add"))

    assert_equal ["file", %w[i add]], [flag.arg.name, cmd.aliases]
    assert_equal 1, U.spec_arg("files", var: true, var_min: 1).var_min
    assert_includes README, %(  Ferro::Usage.spec_cmd("install", aliases: Ferro::Usage.aliases("i", "add")))
  end

  def test_the_spec_example
    error = assert_raises(U::Error::UsageErr::KdlError) { U::Spec.from_str("flag {") }

    assert error.message.start_with?("Failed to parse KDL document: ")
  end

  def test_the_readme_names_the_bound_version_and_the_tag
    version = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "usage-lib"\nversion = "([^"]+)"$/, 1]

    assert_includes README, "usage-lib #{version}"
    tag = README[%r{tag: "ferro-usage-lib/v([^"]+)"}, 1]
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # The tag of a released version: a release commit names its own tag,
    # and the commits before it the last one (the bump task changes no
    # README, so it cannot name the version it is about to release).
    assert_includes changelog, "## [#{tag}] - "
  end
end
