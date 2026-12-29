# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../../tasks/checked_runs"

# Tests that a CI run builds the files of each gem it releases where
# Cutter's release job takes them from (docs/contributors/design/repository.md,
# "Versions and releases"), and records the gems it checked.
class TestCiRelease < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def setup
    @workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    @jobs = @workflow.fetch("jobs")
  end

  # A gem added to FERRO_GEMS needs a package, and Cutter's settings are the
  # one place that lists the packages.
  def test_each_gem_is_a_package_with_its_tag_prefix_and_changelog
    listed = YAML.safe_load_file(File.join(ROOT, ".config/cutter.yml")).fetch("packages").map { |package| package.values_at("prefix", "changelog") }
    expected = FERRO_GEMS.map { |ferro_gem| ["#{ferro_gem.name}/", "#{ferro_gem.dir}/CHANGELOG.md"] }

    assert_equal expected.sort, listed.sort
  end

  # The macOS job builds arm64-darwin's precompiled gems, since a run holds
  # one macOS runner, and the precompiled job builds every other platform's,
  # so no platform is built twice, and the package job takes the gems of
  # each by the name it was kept under.
  def test_each_platform_s_precompiled_gems_are_built_in_one_job
    gate_platforms = @jobs.dig("gate", "strategy", "matrix", "include").filter_map { |entry| entry["precompiled"] }
    job_platforms = @jobs.dig("precompiled", "strategy", "matrix", "include").map { |entry| entry.fetch("platform") }

    assert_equal %w[arm64-darwin], gate_platforms
    assert_equal %w[aarch64-linux-gnu aarch64-mingw-ucrt x64-mingw-ucrt x86_64-linux-gnu], job_platforms.sort
    assert_equal ["precompiled-${{ matrix.precompiled }}"], kept_by("gate")
    assert_equal ["precompiled-${{ matrix.platform }}"], kept_by("precompiled")
    assert_equal "precompiled-*", @jobs.fetch("package").fetch("steps").filter_map { |step| step.dig("with", "pattern") }.first
    assert_empty %w[gate precompiled] - @jobs.fetch("package").fetch("needs")
  end

  # A Linux build runs a container, so each Linux entry of the precompiled
  # job names its image by digest, and the build step passes it on.
  def test_each_linux_build_names_its_image_by_digest
    job = @jobs.fetch("precompiled")
    entries = job.dig("strategy", "matrix", "include").select { |entry| entry.fetch("platform").end_with?("-linux-gnu") }
    step = job.fetch("steps").find { |candidate| candidate.fetch("run", "").include?("manylinux-gem.sh") }

    assert_equal %w[aarch64-linux-gnu x86_64-linux-gnu], entries.map { |entry| entry.fetch("platform") }.sort
    entries.each { |entry| assert_match(/@sha256:\h{64}\z/, entry.fetch("image")) }
    assert_equal "${{ matrix.image }}", step.dig("env", "IMAGE")
    assert_includes step.fetch("run"), '"$IMAGE"'
  end

  # The Actions caches share 10 GB, so each cache is written only where a
  # hit saves more than its size costs (docs/contributors/design/gate.md,
  # "The Actions caches"): mise-action's is off everywhere, and Cargo's
  # output is kept between runs only by the builds a matrix entry marks
  # cargo_cache. Every build keeps it for the gems built after the first,
  # which compile the shared libraries' crates once
  # (docs/contributors/design/repository.md, "Precompiled gems"). The key
  # holds PlatformGem's file, which lays the folder out.
  def test_every_build_shares_cargos_output_and_only_marked_builds_keep_it
    %w[gate precompiled].each do |name|
      steps = @jobs.fetch(name).fetch("steps")
      named = steps.select { |step| step.fetch("run", "").include?("FERRO_CARGO_TARGET=") }
      cached = steps.select { |step| step.dig("with", "path") == "tmp/cargo-target" }

      assert_equal 1, named.size, name
      assert_equal "env.GEMS != ''", named.first.fetch("if"), name
      cached.each do |step|
        assert_includes step.fetch("if"), "matrix.cargo_cache", name
        assert_includes step.dig("with", "key"), "'tasks/platform_gem.rb'", name
      end
      steps.select { |step| step.fetch("uses", "").start_with?("jdx/mise-action") }.each do |step|
        assert_equal false, step.dig("with", "cache"), "#{name}: #{step['name'] || step['uses']} keeps mise's cache"
      end
    end
  end

  # A name that is no gem, or a gem with no smoke script to run against its
  # installed precompiled gem, would fail every run.
  def test_the_precompiled_builds_list_only_gems_they_can_build_and_check
    refute_empty listed
    listed.each do |short_name|
      ferro_gem = FERRO_GEMS.find { |candidate| candidate.short_name == short_name }

      refute_nil ferro_gem, "the choose_gems job lists #{short_name}, which is no gem"
      refute_empty ferro_gem.smoke.to_s, "#{short_name} has no smoke script for its precompiled gem"
    end
  end

  # A gem's precompiled gem installs only beside the precompiled gems of
  # the gems it needs, so each of those has a precompiled build too, and
  # comes first in the list, which a run builds in its order.
  def test_each_gem_with_a_precompiled_build_comes_after_the_gems_it_needs
    listed.each do |short_name|
      FERRO_GEMS.find { |candidate| candidate.short_name == short_name }.needs.each do |needed|
        assert_includes listed, needed, "#{short_name} has a precompiled build, and #{needed}, which it needs, has none"
        assert_operator listed.index(needed), :<, listed.index(short_name), "#{needed} comes after #{short_name}, which needs it"
      end
    end
  end

  # Each build step runs one rake for every gem the job builds, so a gem
  # that several of them need, which each one's build builds first, builds
  # once.
  def test_each_job_builds_its_gems_in_one_rake
    steps = %w[gate precompiled].flat_map { |name| @jobs.fetch(name).fetch("steps") }
    builds = steps.select { |step| step.fetch("run", "").match?(/package:native|manylinux-gem\.sh/) }

    assert_equal 3, builds.size
    builds.each do |step|
      assert_equal 1, step.fetch("run").scan(/bundle exec rake|manylinux-gem\.sh/).size, step.fetch("name")
      refute_match(/for gem in \$GEMS; do\s*\n/, step.fetch("run"), step.fetch("name"))
    end
  end

  # Cutter tells whose a file is by the folder it is in, named by the gem's
  # tag prefix.
  def test_the_package_job_puts_each_gem_s_files_in_the_folder_of_its_tag_prefix
    files = lay_out(%w[url urlpattern arboard], pkg: %w[
      ferro-url-0.1.0-arm64-darwin.gem
      ferro-url-0.1.0-x86_64-linux-gnu.gem
      ferro-urlpattern-0.1.0-arm64-darwin.gem
      ferro-std-0.1.0-arm64-darwin.gem
    ])

    assert_equal %w[
      ferro-arboard/ferro-arboard-0.1.0.gem
      ferro-url/ferro-url-0.1.0-arm64-darwin.gem
      ferro-url/ferro-url-0.1.0-x86_64-linux-gnu.gem
      ferro-url/ferro-url-0.1.0.gem
      ferro-urlpattern/ferro-urlpattern-0.1.0-arm64-darwin.gem
      ferro-urlpattern/ferro-urlpattern-0.1.0.gem
    ], files
  end

  # prepare's versions output lists each gem the run releases, by its tag
  # prefix, and Cutter releases a gem only with a file of its own.
  def test_a_run_builds_each_gem_it_releases_beside_those_its_changes_reach
    outputs = choose(built: "url", versions: '{"ferro-arboard/":"0.9.0","ferro-icu_properties/":"0.1.0"}')

    assert_equal "arboard icu_properties url", outputs.fetch("gems")
    assert_equal "icu_properties url", outputs.fetch("precompiled")
  end

  def test_a_run_that_releases_nothing_builds_the_gems_its_changes_reach
    assert_equal({ "gems" => "url", "precompiled" => "url" }, choose(built: "url"))
    assert_equal({ "gems" => "", "precompiled" => "" }, choose(built: ""))
  end

  # A job's runner is fixed before its steps run, and Cutter releases
  # nothing from a run with a skipped job, so a job with nothing to do starts
  # on Linux and holds no macOS or Windows runner.
  def test_a_job_with_no_gem_to_build_or_check_takes_a_linux_runner
    assert_equal "${{ needs.choose_gems.outputs.precompiled == '' && 'ubuntu-latest' || matrix.runner }}", @jobs.dig("precompiled", "runs-on")
    assert_equal "${{ matrix.os == 'macos-latest' && needs.choose_gems.outputs.macos != 'true' " \
      "&& needs.choose_gems.outputs.precompiled == '' && 'ubuntu-latest' || matrix.os }}", @jobs.dig("gate", "runs-on")
    %w[gate precompiled].each do |name|
      idle = @jobs.fetch(name).fetch("steps").reject { |step| step.fetch("if", "").match?(/env\.(?:CHECKS|GEMS)/) }

      assert_equal ((name == "gate") ? [] : ["actions/checkout"]), idle.map { |step| step.fetch("uses", step["name"])[/\A[^@]+/] }, name
    end
  end

  # The choose_gems job reads the records of earlier runs from GitHub's
  # API, and only on a run on trunk for a push or a dispatch, so every
  # other run, such as the build cop's on a bisect/ branch, checks every gem.
  def test_only_a_run_on_trunk_for_a_push_or_a_dispatch_reads_the_records
    job = @jobs.fetch("choose_gems")
    step = job.fetch("steps").find { |each| each["id"] == "select" }

    assert_equal "read", job.dig("permissions", "actions")
    assert_equal "${{ github.ref == 'refs/heads/trunk' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch') }}",
      step.dig("env", "ON_TRUNK")
    assert_includes step.fetch("run"), "ruby tasks/checked_runs.rb"
    %w[bases checked wayland].each { |name| assert_equal "${{ steps.select.outputs.#{name} }}", job.dig("outputs", name) }
  end

  # A run on trunk records the gems it checked last in the package job,
  # which starts only once every gate and precompiled job passed, under the
  # name tasks/checked_runs.rb reads; no other run records anything.
  def test_a_run_on_trunk_records_the_gems_it_checked_once_its_checks_pass
    steps = @jobs.fetch("package").fetch("steps")
    upload = steps.last

    assert_equal "#{CheckedRuns::PREFIX} ${{ env.RECORD }}", upload.dig("with", "name")
    assert_equal "github.ref == 'refs/heads/trunk' && env.RECORD != ''", upload.fetch("if")
    assert_equal "${{ needs.choose_gems.outputs.record }}", @jobs.dig("package", "env", "RECORD")
    assert_equal "${{ steps.select.outputs.record }}", @jobs.dig("choose_gems", "outputs", "record")
    assert_equal "${{ needs.choose_gems.outputs.checked }}", @jobs.dig("package", "env", "CHECKED")
  end

  # The container's root owns what the container creates, and the checkout's
  # owner writes into tmp/ too, so the script makes it before the container
  # starts.
  def test_the_manylinux_script_makes_tmp_before_the_container_starts
    Dir.mktmpdir do |dir|
      bin = File.join(dir, "bin")
      FileUtils.mkdir_p(bin)
      File.write(File.join(bin, "mise"), "#!/bin/sh\nexit 0\n")
      File.write(File.join(bin, "container"), "#!/bin/sh\ntest -d tmp && echo tmp-made-before-the-container\n")
      FileUtils.chmod(0o755, [File.join(bin, "mise"), File.join(bin, "container")])
      _, status = Open3.capture2e("git", "init", "--quiet", chdir: dir)
      assert_predicate status, :success?
      env = { "PATH" => [bin, ENV.fetch("PATH")].join(File::PATH_SEPARATOR), "CONTAINER" => "container" }
      text, status = Open3.capture2e(env, "sh", File.join(ROOT, ".github/scripts/manylinux-gem.sh"), "image", "url", chdir: dir)

      assert_predicate status, :success?, text
      assert_includes text, "tmp-made-before-the-container"
    end
  end

  # The names a job's artifacts are kept under.
  private def kept_by(name)
    @jobs.fetch(name).fetch("steps").select { |step| step["uses"].to_s.start_with?("actions/upload-artifact@") }.map { |step| step.dig("with", "name") }
  end

  # Every gem the choose_gems job lists as one with precompiled gems, in its
  # order.
  private def listed
    @listed ||= choose(built: FERRO_GEMS.map(&:short_name).join(" ")).fetch("precompiled").split
  end

  # The choose step's outputs, by name, for a run whose changes reach the
  # builds of the gems +built+ and that releases +versions+.
  private def choose(built:, versions: "{}")
    script = @jobs.fetch("choose_gems").fetch("steps").find { |step| step["id"] == "choose" }.fetch("run")
    Dir.mktmpdir do |dir|
      output = File.join(dir, "output")
      _, status = Open3.capture2e({ "BUILT" => built, "VERSIONS" => versions, "GITHUB_OUTPUT" => output }, "bash", "-e", "-c", script, chdir: ROOT)

      assert_predicate status, :success?
      File.read(output).lines(chomp: true).to_h { |line| line.split("=", 2) }
    end
  end

  # The files the package job's step puts in release/, by their paths there,
  # with stand-ins for the gems, for gem build, and for the precompiled gems
  # it downloaded.
  private def lay_out(gems, pkg:)
    script = @jobs.fetch("package").fetch("steps").find { |step| step["name"] == "Lay out each gem's files" }.fetch("run")
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p([*gems.map { |gem| "#{dir}/gems/#{gem}" }, "#{dir}/pkg", "#{dir}/vendor", "#{dir}/bin"])
      pkg.each { |name| File.write("#{dir}/pkg/#{name}", name) }
      File.write("#{dir}/vendor/patched_crates.rb", "")
      File.write("#{dir}/bin/gem", %(#!/bin/sh\ntouch "${2%.gemspec}-0.1.0.gem"\n))
      FileUtils.chmod(0o755, "#{dir}/bin/gem")
      env = { "PATH" => ["#{dir}/bin", ENV.fetch("PATH")].join(File::PATH_SEPARATOR), "GEMS" => gems.join(" ") }
      printed, status = Open3.capture2e(env, "bash", "-e", "-c", script, chdir: dir)

      assert_predicate status, :success?, printed
      Dir.glob("**/*.gem", base: "#{dir}/release").sort
    end
  end
end
