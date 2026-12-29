# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/ferro_gems"

# Tests that each offering gem's real extconf.rb hands an installer's
# arguments to Cargo (docs/contributors/design/cargo-features.md).
class TestOptionSets < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Each offering gem's Cargo.toml declares every feature a set names, and
  # its extconf.rb passes an installer's arguments to Cargo: written with
  # each set, the real Makefile asks Cargo for that set's features. Each
  # set, and each gem's default build, is a test of its own, since each
  # writes a Makefile with mkmf, which takes seconds on Windows.
  FERRO_GEMS.reject { |ferro_gem| ferro_gem.option_sets.empty? }.each do |ferro_gem|
    name = ferro_gem.short_name.tr("-", "_")
    ferro_gem.option_sets.each do |set, options|
      define_method("test_#{name}_hands_its_#{set.tr('-', '_')}_set_to_cargo") do
        manifest = File.read(File.join(ROOT, ferro_gem.dir, ferro_gem.crate, "Cargo.toml"))
        table = manifest[/^\[features\]\n(.*?)\n\n/m, 1].to_s
        features = options.grep(/\A--features=/).flat_map { |option| option.delete_prefix("--features=").split(",") }
        features.each { |feature| assert_match(/^#{Regexp.escape(feature)} = /, table, "#{ferro_gem.name}: #{set}") }

        makefile = makefile(ferro_gem, options)

        assert_includes makefile, "RB_SYS_CARGO_FEATURES ?= #{features.join(',')}\n", "#{ferro_gem.name}: #{set}"
        args = makefile[/^RB_SYS_EXTRA_CARGO_ARGS \?= (.*)$/, 1].split

        assert_equal options.include?("--no-default-features"), args.include?("--no-default-features"), set
      end
    end

    define_method("test_#{name}_s_default_build_keeps_its_default_features") do
      default = makefile(ferro_gem, [])

      refute_includes default[/^RB_SYS_EXTRA_CARGO_ARGS \?= (.*)$/, 1], "--no-default-features"
    end

    # mkmf reads "--features gtk3", with a space, as --features alone, true,
    # and drops the next word, so extconf.rb says how to write it instead
    # of building the default.
    define_method("test_#{name}_refuses_a_bare_features_flag_before_cargo_runs") do
      output, status = extconf(ferro_gem, %w[--features gtk3])

      refute_predicate status, :success?
      assert_includes output, "--features takes a comma-separated list, as Cargo's does: --features="
    end
  end

  private def extconf(ferro_gem, arguments)
    script = File.join(ROOT, ferro_gem.dir, ferro_gem.crate, "extconf.rb")
    Dir.mktmpdir("ferro-option-sets") do |dir|
      output, status = Open3.capture2e(RbConfig.ruby, script, *arguments, chdir: dir)
      yield dir, output if block_given? && status.success?
      [output, status]
    end
  end

  private def makefile(ferro_gem, arguments)
    written = nil
    output, status = extconf(ferro_gem, arguments) { |dir, _| written = File.read(File.join(dir, "Makefile")) }
    assert status.success?, output
    written
  end
end
