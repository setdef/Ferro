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

  # The spec of the README's Example section, as it reads it.
  def deploy_spec
    spec(README[/^  spec = Ferro::UsageLib::Spec\.from_str\(<<~KDL\)\n(.*?)^  KDL\n/m, 1].gsub(/^  /, ""))
  end

  def test_the_first_example
    output = U::Parser.new(deploy_spec).parse(%w[deploy -v run 1.4.0])

    assert_equal({ "verbose" => "true", "env" => "staging" }, output.flags.to_h { |flag, value| [flag.name, value.to_s] })
    assert_includes README, %(output.flags.to_h { |flag, value| [flag.name, value.to_s] }  # => {"verbose" => "true", "env" => "staging"})
  end

  # The example needs usage's help pages, which a build without cli-help
  # lacks.
  def test_the_help_example
    return refute_includes U::FEATURES, "cli-help" unless U.const_defined?(:Docs, false)

    spec = deploy_spec
    help = U::Docs::Cli.render_help(spec, spec.cmd.subcommands["rollback"], false)
    printed = README[/^prints\n\n((?:  .*\n|\n)+?)\S/, 1].gsub(/^  /, "").sub(/\n+\z/, "\n")

    assert_equal help, printed
  end

  def test_the_mistake_example
    error = assert_raises(U::Miette::Error) { U::Parser.new(deploy_spec).parse(%w[deploy run]) }

    assert_equal "Missing required arg: <version>", error.message
    assert_includes README, %(# prints "Missing required arg: <version>")
  end

  def test_the_change_example
    spec = deploy_spec
    edited = spec.dup
    root = edited.cmd.dup
    root.flags = root.flags + [U.spec_flag("-q", "--quiet", help: "Print nothing", global: true)]
    edited.cmd = root

    assert_equal %w[verbose quiet], edited.cmd.flags.map(&:name)
    assert_raises(FrozenError) { edited.cmd.help = "Deploys the app" }
    assert_includes README, %(  edited.cmd.help = "Deploys the app"\n  # raises FrozenError)
  end

  def test_the_readme_names_the_bound_version_and_the_tag
    version = File.read(File.join(ROOT, "Cargo.lock"))[/^name = "usage-lib"\nversion = "([^"]+)"$/, 1]

    assert_includes README, "usage-lib #{version}"
    tag = README[%r{tag: "ferro-usage_lib/v([^"]+)"}, 1]
    changelog = File.read(File.join(ROOT, "CHANGELOG.md"))

    # The tag of a released version: a release commit names its own tag,
    # and the commits before it the last one (the bump task changes no
    # README, so it cannot name the version it is about to release).
    assert_includes changelog, "## [#{tag}] - "
  end
end
