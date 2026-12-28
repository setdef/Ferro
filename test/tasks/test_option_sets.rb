# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require "yaml"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/package_check"

# Tests the Cargo features a gem offers at install
# (docs/contributors/design/cargo-features.md): how FERRO_OPTIONS chooses
# one for the repository's own build, that Clippy, CI, and the packaging
# check cover each, and that each offering gem's real extconf.rb hands an
# installer's arguments to Cargo.
class TestOptionSets < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  SETS = { "gtk3" => %w[--no-default-features --features=gtk3], "big" => %w[--features=big] }.freeze

  private def gem(short_name: "rfd", **overrides)
    FerroGem.new(short_name:, name: "ferro-#{short_name}", crate: "ext/ferro_#{short_name}",
      extension: "lib/ferro/#{short_name}/ferro_#{short_name}", packaged: [], native_namespace: "Ferro::X",
      platform_sigs: {}, platform_probe: "", smoke: "", option_sets: SETS, **overrides)
  end

  private def env(value)
    { FerroGem::OPTIONS => value }
  end

  def test_a_gem_offers_no_option_set_unless_it_says_so
    plain = gem(option_sets: {})

    assert_empty plain.option_sets
    assert_empty plain.chosen_options({}, [plain])
    assert_equal [[]], plain.clippy_feature_sets
  end

  def test_without_a_choice_each_gem_builds_its_default
    subject = gem

    [{}, env(""), env(" , ")].each do |none|
      assert_nil subject.chosen_set(none, [subject])
      assert_empty subject.chosen_options(none, [subject])
      assert_equal "tmp", subject.build_tmp_dir(none, [subject])
    end
  end

  def test_a_choice_names_the_gem_and_its_set
    rfd = gem
    other = gem(short_name: "time")
    chosen = env("rfd:gtk3, time:big")

    assert_equal({ "rfd" => "gtk3", "time" => "big" }, FerroGem.chosen_sets([rfd, other], chosen))
    assert_equal %w[--no-default-features --features=gtk3], rfd.chosen_options(chosen, [rfd, other])
    assert_equal %w[--features=big], other.chosen_options(chosen, [rfd, other])
    assert_equal "tmp/options/rfd/gtk3", rfd.build_tmp_dir(chosen, [rfd, other])
  end

  def test_a_choice_that_names_nothing_real_raises
    rfd = gem
    {
      "url:gtk3" => 'no gem is named "url"',
      "rfd:gtk5" => 'ferro-rfd offers no option set "gtk5"; it offers ["gtk3", "big"]',
      "rfd" => "ferro-rfd offers no option set nil",
      "rfd:gtk3,rfd:big" => "ferro-rfd builds one option set, not gtk3 and big",
    }.each do |value, message|
      error = assert_raises(ArgumentError, value) { FerroGem.chosen_sets([rfd], env(value)) }
      assert_includes error.message, message, value
    end
  end

  def test_clippy_lints_every_set_with_the_test_hooks_where_the_gem_has_them
    assert_equal [[], *SETS.values], gem.clippy_feature_sets
    hooked = gem(test_hooks: true)

    assert_equal [
      [],
      %w[--features test-hooks],
      %w[--no-default-features --features=gtk3 --features test-hooks],
      %w[--features=big --features test-hooks],
    ], hooked.clippy_feature_sets
  end

  def test_the_packaging_check_installs_each_set_by_its_label
    assert_equal({ "rfd:gtk3" => SETS["gtk3"], "rfd:big" => SETS["big"] }, PackageCheck::Target.of(gem).option_sets)
  end

  # CI checks the option sets in an options job for each system a set
  # changes code on, or in the parts of one system's sets that its jobs
  # take between them, each running rake gate:option_sets there, as the
  # pre-push hook checks a gem's sets (docs/contributors/design/gate.md,
  # "Option sets in CI"), but for macOS's, which the gate's one macOS job
  # checks ("The macOS job"). A set has no job of its own.
  def test_ci_checks_the_option_sets_in_jobs_for_each_system_a_set_changes_code_on
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    job = workflow.dig("jobs", "options")
    systems = { "ubuntu-latest" => "linux", "windows-latest" => "windows" }
    offered = FERRO_GEMS.flat_map { |ferro_gem| ferro_gem.option_platforms.values }.flatten.uniq
    taking = job.dig("strategy", "matrix", "include").group_by { |entry| systems.fetch(entry.fetch("os")) }

    refute_empty offered
    assert_equal offered.sort, [*taking.keys, "macos"].sort
    assert workflow.dig("jobs", "gate", "steps").any? { |step| step["run"].to_s.include?("gate:macos") }
    taking.each do |system, entries|
      parts = entries.map { |entry| entry["part"] }
      whole = parts == [nil] || parts.sort == Array.new(parts.size) { |index| "#{index}/#{parts.size}" }

      assert whole, "the parts of #{system}'s option sets: #{parts.inspect}"
    end
    step = job.fetch("steps").find { |candidate| candidate["run"].to_s.include?("gate:option_sets") }
    assert_equal "${{ needs.choose_gems.outputs.bases }}", step.dig("env", "BASES")
    assert_equal "${{ matrix.part }}", step.dig("env", "PART")
    assert_equal 2, step.fetch("run").scan(%q(rake "gate:option_sets[$BASES,$PART]")).size
    assert_equal %w[prepare choose_gems], job.fetch("needs")
  end

  # The most option sets one of a system's options jobs may take, from the
  # times gate.md's "Option sets in CI" gives. A set added past them fails
  # the test below, and the system takes one more part.
  MOST_SETS = { "linux" => 9, "windows" => 4 }.freeze

  def test_no_options_job_takes_more_sets_than_its_system_allows
    job = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).dig("jobs", "options")
    systems = { "ubuntu-latest" => "linux", "windows-latest" => "windows" }
    jobs = job.dig("strategy", "matrix", "include").group_by { |entry| systems.fetch(entry.fetch("os")) }

    assert_equal MOST_SETS.keys.sort, jobs.keys.sort
    jobs.each do |system, entries|
      sets = FERRO_GEMS.sum { |ferro_gem| ferro_gem.option_platforms.values.count { |platforms| platforms.include?(system) } }

      assert_operator sets.fdiv(entries.size).ceil, :<=, MOST_SETS.fetch(system),
        "#{system}'s #{entries.size} options jobs take #{sets} sets: add a part (docs/contributors/design/gate.md, \"Option sets in CI\")"
    end
  end

  # The pre-push hook checks a set on each platform where its features
  # change the code, and CI's job for that platform checks it too.
  def test_each_set_names_the_platforms_where_it_changes_the_code
    FERRO_GEMS.each do |ferro_gem|
      assert_equal ferro_gem.option_sets.keys.sort, ferro_gem.option_platforms.keys.sort, ferro_gem.name
      ferro_gem.option_platforms.each do |set, platforms|
        label = "#{ferro_gem.short_name}:#{set}"

        refute_empty platforms, label
        assert_empty platforms - FerroGem::PLATFORMS, label
      end
    end
  end

  def test_a_gem_checks_on_a_platform_the_sets_that_change_its_code_there
    subject = gem(option_platforms: { "gtk3" => %w[linux], "big" => FerroGem::PLATFORMS })

    assert_equal %w[gtk3 big], subject.option_sets_on("linux")
    assert_equal %w[big], subject.option_sets_on("windows")
    assert_empty subject.option_sets_on(nil)
  end

  def test_the_host_platform_is_named_as_an_extension_names_it
    assert_equal "linux", FerroGem.host_platform("linux-gnu")
    assert_equal "macos", FerroGem.host_platform("darwin25")
    assert_equal "windows", FerroGem.host_platform("mingw32")
    assert_equal "windows", FerroGem.host_platform("mswin64")
    assert_nil FerroGem.host_platform("freebsd14.1")
  end

  def test_some_gem_offers_option_sets
    refute_empty FERRO_GEMS.reject { |ferro_gem| ferro_gem.option_sets.empty? }
  end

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
