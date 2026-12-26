# frozen_string_literal: true

require "test_helper"
require "yaml"
require_relative "../../tasks/precompiled_rubies"

# Tests that mise.toml, CI, and the precompiled gems' list build and test
# on one Ruby 4.1: Outfit's, from one release of outfit-rb/builds, on
# every system.
class TestOutfitPin < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  TOOL = "github:outfit-rb/builds"

  # The platforms, as mise names them, that a contributor or CI installs
  # Ruby 4.1 on.
  PLATFORMS = %w[linux-x64 linux-arm64 macos-arm64 windows-x64 windows-arm64].freeze

  def test_mise_toml_pins_one_release_of_outfit_rb_builds_with_each_platform_s_sha_256
    assert_equal "1.0.0", entry.fetch("version")
    PLATFORMS.each do |platform|
      assert_match(/\Asha256:\h{64}\z/, entry.dig("platforms", platform, "checksum"), platform)
    end
  end

  # core ruby would be a second Ruby 4.1, or a second source of one.
  def test_mise_toml_takes_no_ruby_from_anywhere_else
    assert_empty mise.scan(/^(?:ruby = |\[tools\.(?:ruby|"http:outfit-ruby")\]|ruby\.precompiled_url)/)
  end

  # ARM64 Linux's default ruby needs glibc 2.39, and the precompiled gem's
  # build runs in manylinux_2_28, which the opt-in ruby runs in.
  def test_arm64_linux_takes_the_opt_in_ruby_which_runs_in_manylinux_2_28
    assert_equal "ruby-4.1.0.arm64_linux_optin.tar.gz", entry.dig("platforms", "linux-arm64", "asset_pattern")
  end

  # On Windows, bin/windows-env puts Ruby 4.1 first on PATH itself, and
  # mise x -- ruby stays RubyInstaller's Ruby 4.0.
  def test_windows_keeps_ruby_4_1_off_path
    %w[windows-x64 windows-arm64].each do |platform|
      assert_equal ".", entry.dig("platforms", platform, "bin_path"), platform
      assert_equal 1, entry.dig("platforms", platform, "strip_components"), platform
    end
  end

  def test_every_precompiled_gem_s_host_ruby_is_4_1_0
    rubies = PrecompiledRubies.new

    rubies.entries.flat_map(&:platforms).uniq.each do |platform|
      host = rubies.for(platform).find(&:host)

      assert_equal %w[4.1.0 4.1.0], [host.id, host.abi], platform
    end
  end

  # setup-ruby has no Outfit ruby, so no job takes Ruby 4.1 from it: on
  # Linux and macOS, mise installs it.
  def test_ci_s_ruby_4_1_jobs_on_linux_and_macos_install_it_with_mise
    %w[gate options].each do |name|
      steps = jobs.dig(name, "steps")
      setup_ruby = steps.select { |step| step.fetch("uses", "").start_with?("ruby/setup-ruby") }
      installs = steps.select { |step| step.fetch("uses", "").start_with?("jdx/mise-action") }

      refute_empty setup_ruby, name
      setup_ruby.each { |step| assert_includes step.fetch("if"), "matrix.ruby == '4.0'", name }
      assert(installs.any? { |step| step.fetch("if").include?("matrix.ruby == '4.1'") && step.dig("with", "install_args").split.include?(TOOL) }, name)
    end
  end

  def test_every_ci_step_that_installs_ruby_4_1_with_mise_installs_outfit_s
    steps = jobs.values.flat_map { |job| job.fetch("steps", []) }
    installed = steps.filter_map { |step| step.dig("with", "install_args") if step.fetch("uses", "").start_with?("jdx/mise-action") }

    refute_empty installed
    installed.each do |args|
      assert_includes args.split, TOOL
      refute_includes args.split, "ruby"
      refute_includes args.split, "http:outfit-ruby"
    end
  end

  private def jobs
    YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).fetch("jobs")
  end

  private def mise
    File.read(File.join(ROOT, "mise.toml")).lines.grep_v(/\A\s*#/).join
  end

  # mise.toml's table for TOOL, read for the few forms it takes: the Ruby
  # standard library has no TOML parser.
  private def entry
    table = mise[/^\[tools\."#{Regexp.escape(TOOL)}"\]\n(.*?)(?=^\[|\z)/m, 1].to_s
    platforms = table.scan(/^platforms\.([\w-]+) = \{(.*)\}$/).to_h do |platform, pairs|
      [platform, pairs.scan(/(\w+) = (?:"([^"]*)"|(\d+))/).to_h { |key, string, number| [key, string || number.to_i] }]
    end
    { "version" => table[/^version = "([^"]*)"$/, 1], "platforms" => platforms }
  end
end
