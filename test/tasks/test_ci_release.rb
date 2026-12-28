# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../../tasks/checked_runs"

# Tests that CI's release job can release every gem: Cutter releases a tag
# only of a gem its packages input lists, and only when every other job of
# the tag's run passed (docs/contributors/design/repository.md, "Versions and
# releases").
class TestCiRelease < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Cutter's settings, which its version and release workflows both read.
  SETTINGS = File.join(ROOT, ".config/cutter.yml")

  # Where the project says whether releases are held.
  DESIGN = File.join(ROOT, "docs/contributors/design/repository.md")

  def setup
    @jobs = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).fetch("jobs")
    @release = @jobs.fetch("release")
    @settings = YAML.safe_load_file(SETTINGS)
  end

  # Cutter's tag prefix and v start the gem's tags, which
  # tasks/version_files.rb reads.
  def test_each_gem_is_a_package_with_its_tag_prefix_and_changelog
    listed = @settings.fetch("packages").map { |package| [package.fetch("prefix"), package.fetch("changelog")] }
    expected = FERRO_GEMS.map { |ferro_gem| [ferro_gem.tag_prefix.delete_suffix("v"), "#{ferro_gem.dir}/#{ferro_gem.changelog}"] }

    assert_equal expected.sort, listed.sort
  end

  # A file that gives one of Cutter's settings makes Cutter ignore every
  # input of its kind, so an input beside the file would be read by no one.
  def test_cutter_s_jobs_take_their_packages_from_the_settings_file_alone
    [@release, @jobs.fetch("version")].each do |job|
      refute job.fetch("with", {}).key?("packages"), job.fetch("uses")
    end
  end

  # A job left out of needs could still be running when Cutter counts the
  # run's jobs, and Cutter would stop the release. The jobs that need the
  # release job start after it has ended, so Cutter leaves them out: the
  # rubygems job, and the CI job, which the README's badge reads.
  def test_the_release_job_needs_every_other_job_but_those_after_it
    after = %w[ci rubygems]

    after.each { |name| assert below?(name, "release"), name }
    assert_equal (@jobs.keys - ["release", *after]).sort, @release.fetch("needs").sort
  end

  # Cutter's rubygems.yml pushes the gems of each release to RubyGems.org
  # with trusted publishing, from a job that needs the release job and alone
  # may ask GitHub for the job's ID token, in the rubygems environment, whose
  # rules decide which runs may push (Cutter's docs/how-to/push-gems.md).
  def test_the_rubygems_job_publishes_what_the_release_job_released
    rubygems = @jobs.fetch("rubygems")

    assert_equal @release.fetch("uses").sub("/release.yml@", "/rubygems.yml@"), rubygems.fetch("uses")
    assert_equal "release", rubygems.fetch("needs")
    assert_equal "${{ !cancelled() && needs.release.outputs.published == 'true' }}", rubygems.fetch("if")
    assert_equal({ "releases" => "${{ needs.release.outputs.releases }}", "environment" => "rubygems" }, rubygems.fetch("with"))
    assert_equal({ "contents" => "read", "id-token" => "write", "issues" => "write" }, rubygems.fetch("permissions"))
  end

  # Cutter's release job files an issue for a stopped tag, and cannot start
  # in a job that does not grant it.
  def test_the_release_job_may_file_issues
    assert_equal "write", @release.fetch("permissions").fetch("issues")
  end

  # A passing run for trunk releases each gem whose CHANGELOG calls for a
  # release unless release-without-tag is false in the settings file
  # (Cutter's docs/reference/release.md, "Stopping a release"). The file
  # says false exactly while the design document says releases are held,
  # so neither the hold nor its note can be lifted without the other.
  def test_releases_are_held_exactly_while_the_design_document_says_so
    section = File.read(DESIGN, encoding: Encoding::UTF_8)[/^### Releasing through Cutter$.*?(?=^##)/m]
    held = section.split.join(" ").include?("Releases are held until")

    assert_equal !held, @settings.fetch("release-without-tag", true)
  end

  # Cutter's release workflow's own steps read the input, to choose the
  # run's concurrency group and whether to download the release's files,
  # and only the settings file holds releases that are on their way, so the
  # input never says false.
  def test_the_release_job_does_not_turn_releases_off
    assert_equal true, @release.fetch("with").fetch("release-without-tag", true)
  end

  # GitHub skips a job whose needs include a failed job, and a skipped
  # release job files no issue for a tag that never released. Cutter's own
  # check of the run's jobs stops the release and files it, so the job runs
  # unless the run was cancelled. A pull request's run and the scheduled run
  # still skip it: Cutter does nothing in a pull request's, and stops with an
  # error in the scheduled run, which would turn it red.
  def test_the_release_job_runs_after_a_failed_job_but_only_for_a_push_or_a_dispatch
    assert_equal "${{ !cancelled() && (github.event_name == 'push' || github.event_name == 'workflow_dispatch') }}",
      @release.fetch("if")
  end

  # A tag's run proves nothing again, so the gate and option jobs still
  # start, since Cutter counts a skipped job as a failed one, and then do
  # nothing: every gate step is skipped on a tag, and the job takes a Linux
  # runner, so a tag's run holds none of the macOS or Windows slots trunk's
  # runs need. A gate job that builds a platform's precompiled gems takes
  # its own system's runner when the tag has gems to build, and its steps
  # for them run then. The gate's steps run only where CHECKS says so,
  # which it never does on a tag.
  def test_a_tags_run_does_no_gate_or_option_work
    gate = @jobs.fetch("gate")

    assert_equal "choose_gems", gate.fetch("needs")
    assert_equal "${{ (github.ref_type == 'tag' || (matrix.os == 'macos-latest' && needs.choose_gems.outputs.macos != 'true')) " \
      "&& (!matrix.precompiled || needs.choose_gems.outputs.gems == '') && 'ubuntu-latest' || matrix.os }}",
      gate.fetch("runs-on")
    assert gate.dig("env", "CHECKS").start_with?("${{ github.ref_type != 'tag' && ")
    assert_equal "${{ matrix.precompiled && needs.choose_gems.outputs.gems || '' }}", gate.dig("env", "GEMS")
    gate.fetch("steps").each do |step|
      condition = step.fetch("if", "").to_s
      label = "gate: #{step['name'] || step['uses']} runs on a tag"

      assert(condition.include?("env.CHECKS == 'true'") || condition.start_with?("env.GEMS != ''"), label)
    end

    options = @jobs.fetch("options")
    assert_equal "${{ github.ref_type == 'tag' && 'ubuntu-latest' || matrix.os }}", options.fetch("runs-on")
    options.fetch("steps").each do |step|
      assert_includes step.fetch("if", "").to_s, "github.ref_type != 'tag'", "options: #{step['name'] || step['uses']} runs on a tag"
    end
  end

  # The macOS job builds arm64-darwin's precompiled gems, since a run holds
  # one macOS runner, and the precompiled job builds every other platform's,
  # so no platform is built twice, and the gems of each go into the release
  # by the name the package job reads. Only the precompiled job keeps
  # Cargo's output between runs.
  def test_each_platform_s_precompiled_gems_are_built_in_one_job
    gate_platforms = @jobs.fetch("gate").dig("strategy", "matrix", "include").filter_map { |entry| entry["precompiled"] }
    job_platforms = @jobs.fetch("precompiled").dig("strategy", "matrix", "include").map { |entry| entry.fetch("platform") }

    assert_equal %w[arm64-darwin], gate_platforms
    assert_equal %w[aarch64-linux-gnu aarch64-mingw-ucrt x64-mingw-ucrt x86_64-linux-gnu], job_platforms.sort
    assert_empty(@jobs.fetch("gate").fetch("steps").select { |step| step.dig("with", "path") == "tmp/cargo-target" })
    assert_equal gate_platforms.uniq, gate_platforms
    assert_equal ["precompiled-${{ matrix.precompiled }}"], @jobs.fetch("gate").fetch("steps").filter_map { |step| step.dig("with", "name") }
    assert_equal %w[choose_gems gate options precompiled], @jobs.fetch("package").fetch("needs").sort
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

  def test_cutter_is_pinned_by_commit
    assert_match %r{\Asetdef/Cutter/\.github/workflows/release\.yml@\h{40}\z}, @release.fetch("uses")
  end

  # The precompiled job builds each gem the choose_gems job lists, and a
  # release tag of a gem not listed builds nothing, so a name that is no
  # gem, or a gem with no smoke script to run against its installed
  # precompiled gem, would fail every run.
  def test_the_precompiled_job_lists_only_gems_it_can_build_and_check
    listed = choose_gems("branch", "trunk", built: FERRO_GEMS.map(&:short_name).join(" ")).split

    refute_empty listed
    listed.each do |short_name|
      ferro_gem = FERRO_GEMS.find { |candidate| candidate.short_name == short_name }

      refute_nil ferro_gem, "the precompiled job lists #{short_name}, which is no gem"
      refute_empty ferro_gem.smoke.to_s, "#{short_name} has no smoke script for its precompiled gem"
    end
  end

  def test_a_tag_of_a_gem_with_a_precompiled_build_builds_that_gem_alone
    assert_equal "url", choose_gems("tag", "ferro-url/v0.11.4")
  end

  def test_a_tag_of_each_gem_with_a_precompiled_build_builds_that_gem_alone
    %w[std rb_sys bytes magnus percent_encoding form_urlencoded stable_deref_trait writeable zerofrom libc memchr regex smallvec litemap yoke utf8_iter icu_properties_data zerovec zerotrie tinystr potential_utf icu_locale_core icu_collections icu_provider icu_properties idna url usage_lib kdl dirs].each do |short_name|
      assert_equal short_name, choose_gems("tag", "ferro-#{short_name}/v0.1.0")
    end
  end

  # A gem's precompiled gem installs only beside the precompiled gems of
  # the gems it needs, so each of those has a precompiled build too, and
  # comes first in the list, which a run builds in its order.
  def test_each_gem_with_a_precompiled_build_comes_after_the_gems_it_needs
    listed = choose_gems("branch", "trunk", built: FERRO_GEMS.map(&:short_name).join(" ")).split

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

  def test_a_tag_of_a_gem_with_no_precompiled_build_builds_nothing
    assert_equal "", choose_gems("tag", "ferro-arboard/v0.3.1")
  end

  # A job's runner is fixed before its steps run, so the precompiled job
  # reads the list from a job before it, and takes a Linux runner when the
  # list is empty: a tag of a gem with no precompiled build then holds no
  # macOS or Windows runner, and the job still starts for Cutter to count.
  def test_the_precompiled_job_takes_a_linux_runner_when_it_has_no_gem_to_build
    job = @jobs.fetch("precompiled")

    assert_equal "choose_gems", job.fetch("needs")
    assert_equal "${{ needs.choose_gems.outputs.gems == '' && 'ubuntu-latest' || matrix.runner }}", job.fetch("runs-on")
  end

  # A run on trunk builds the precompiled gems of the listed gems whose
  # builds what changed can affect, which tasks/checked_runs.rb gives as
  # built, in the list's order.
  def test_a_run_on_trunk_builds_the_listed_gems_it_builds
    listed = choose_gems("branch", "trunk", built: FERRO_GEMS.map(&:short_name).join(" ")).split

    assert_equal listed.first(2), choose_gems("branch", "trunk", built: listed.first(2).reverse.join(" ")).split
    assert_equal "", choose_gems("branch", "trunk", built: "")
    assert_equal "", choose_gems("branch", "trunk", built: listed.first.chop)
  end

  # The choose_gems job reads the records of earlier runs from GitHub's
  # API, and only on a run on trunk, so a pull request's and the scheduled
  # run check every gem.
  def test_only_a_run_on_trunk_for_a_push_or_a_dispatch_reads_the_records
    job = @jobs.fetch("choose_gems")
    step = job.fetch("steps").find { |each| each["id"] == "select" }

    assert_equal "read", job.dig("permissions", "actions")
    assert_equal "${{ github.ref == 'refs/heads/trunk' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch') }}",
      step.dig("env", "ON_TRUNK")
    assert_includes step.fetch("run"), "ruby tasks/checked_runs.rb"
    %w[bases checked tested].each { |name| assert_equal "${{ steps.select.outputs.#{name} }}", job.dig("outputs", name) }
  end

  # A run on trunk records the gems it checked last in the package job,
  # which starts only once every gate and precompiled job passed, under the
  # name tasks/checked_runs.rb reads; a pull request's and a tag's runs
  # record nothing.
  def test_a_run_on_trunk_records_the_gems_it_checked_once_its_checks_pass
    steps = @jobs.fetch("package").fetch("steps")
    upload = steps.last

    assert_equal "#{CheckedRuns::PREFIX} ${{ env.RECORD }}", upload.dig("with", "name")
    assert_equal "github.ref == 'refs/heads/trunk' && env.RECORD != ''", upload.fetch("if")
    assert_equal "${{ needs.choose_gems.outputs.record }}", @jobs.dig("package", "env", "RECORD")
    assert_equal "${{ steps.select.outputs.record }}", @jobs.dig("choose_gems", "outputs", "record")
    assert_equal "${{ needs.choose_gems.outputs.checked }}", @jobs.dig("package", "env", "CHECKED")
  end

  # A push would cancel a scheduled run waiting in trunk's group, so the
  # scheduled run, which checks every gem, has a group of its own.
  def test_the_scheduled_run_has_a_group_of_its_own
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))

    refute_empty workflow.fetch(true).fetch("schedule")
    assert_includes workflow.dig("concurrency", "group"), "github.event_name == 'schedule' && 'schedule'"
  end

  # A tag's run releases its own tag, as a run with no version job's
  # output would on trunk, whatever the versions say.
  def test_a_tags_run_releases_its_tag
    assert_equal "ferro-arboard/v0.3.1", choose("tag", "ferro-arboard/v0.3.1").fetch("releases")
    assert_equal "ferro-url/v0.11.4", choose("tag", "ferro-url/v0.11.4", versions: '{"ferro-kdl/":"0.5.0"}').fetch("releases")
  end

  # A run on trunk releases each gem the version job names a version for,
  # and builds the precompiled gems of each it releases as well as of each
  # whose build what changed can affect.
  def test_a_run_on_trunk_releases_each_gem_the_version_job_names
    outputs = choose("branch", "trunk", built: "url", versions: '{"ferro-arboard/":"0.9.0","ferro-kdl/":"0.5.0"}')

    assert_equal "ferro-arboard/v0.9.0 ferro-kdl/v0.5.0", outputs.fetch("releases")
    assert_equal "url kdl", outputs.fetch("gems")
  end

  # The version job names no version for a gem with nothing to release,
  # and a pull request's run and the scheduled run skip it, which leaves
  # its output empty.
  def test_a_run_whose_version_job_names_nothing_releases_nothing
    assert_equal "", choose("branch", "trunk", built: "url", versions: "{}").fetch("releases")
    assert_equal({ "gems" => "url", "releases" => "" }, choose("branch", "trunk", built: "url", versions: ""))
  end

  # The release job checks that the version job read the packages it reads,
  # at the same commit of Cutter, before it releases a commit with no tag.
  def test_the_version_job_runs_the_release_job_s_commit_of_cutter
    version = @jobs.fetch("version")

    assert_equal @release.fetch("uses").sub("/release.yml@", "/version.yml@"), version.fetch("uses")
    assert_equal "read", version.dig("permissions", "contents")
  end

  # Cutter stops with an error in the scheduled run and does nothing in a
  # pull request's, so the version job runs for a push or a dispatch alone.
  # The jobs after it run when it was skipped, as GitHub would otherwise
  # skip them too, and each waits for the jobs it reads.
  def test_the_jobs_after_the_version_job_run_when_it_was_skipped
    assert_equal "github.event_name == 'push' || github.event_name == 'workflow_dispatch'", @jobs.fetch("version").fetch("if")
    assert_equal "version", @jobs.fetch("choose_gems").fetch("needs")
    assert_equal "${{ !cancelled() }}", @jobs.fetch("choose_gems").fetch("if")
    %w[gate options precompiled].each do |name|
      assert_equal "${{ !cancelled() && needs.choose_gems.result == 'success' }}", @jobs.fetch(name).fetch("if"), name
    end
    assert_equal "${{ !cancelled() && needs.gate.result == 'success' && needs.options.result == 'success' && needs.precompiled.result == 'success' }}",
      @jobs.fetch("package").fetch("if")
  end

  # GitHub skips a job below a skipped job, not only a job that needs it,
  # so a job added below the version job that has no status function in its
  # condition would be skipped on a pull request's run. The release job has
  # a condition of its own.
  def test_every_job_below_the_version_job_but_the_release_job_names_a_status_function
    below = @jobs.keys.select { |name| below?(name, "version") } - ["release"]

    assert_equal %w[choose_gems ci gate options package precompiled rubygems], below.sort
    below.each { |name| assert_includes @jobs.fetch(name).fetch("if"), "!cancelled()", name }
  end

  # Each job that builds precompiled gems writes each released gem's
  # version before it builds, and keeps the released gems' files by tag
  # prefix for the package job, which lays the release out the same way.
  def test_each_job_that_builds_precompiled_gems_keeps_the_released_gems_files
    %w[gate precompiled].each do |name|
      steps = @jobs.fetch(name).fetch("steps")
      keep = steps.index { |step| step["run"] == ".github/scripts/release-files.sh" }
      upload = steps.index { |step| step.dig("with", "name").to_s.start_with?("precompiled-") }
      write = steps.index { |step| step["name"] == "Write each released gem's version into its files" }

      refute_nil keep, name
      assert_equal "release_files", steps.fetch(keep).fetch("id")
      assert_operator write, :<, keep, name
      assert_operator keep, :<, upload, name
      assert_equal "tmp/release/", steps.fetch(upload).dig("with", "path")
    end
  end

  def test_release_files_keeps_each_released_gem_this_job_built_in_its_tag_prefix_s_folder
    kept, output = release_files(releases: "ferro-url/v0.16.0 ferro-arboard/v0.9.0", gems: "url kdl",
      pkg: %w[ferro-url-0.16.0-x86_64-linux.gem ferro-kdl-0.4.0-x86_64-linux.gem])

    assert_equal ["ferro-url/ferro-url-0.16.0-x86_64-linux.gem"], kept
    assert_equal "kept=true\n", output
  end

  def test_release_files_keeps_nothing_when_this_job_built_no_released_gem
    kept, output = release_files(releases: "ferro-arboard/v0.9.0", gems: "url", pkg: %w[ferro-url-0.15.2-x86_64-linux.gem])

    assert_empty kept
    assert_equal "kept=false\n", output
  end

  # A job builds the gems of several, and a release holds its own gem's
  # files alone.
  def test_release_files_keeps_no_other_gem_s_file
    kept, = release_files(releases: "ferro-url/v0.16.0", gems: "url usage_lib",
      pkg: %w[ferro-url-0.16.0-arm64-darwin.gem ferro-usage_lib-0.10.4-arm64-darwin.gem])

    assert_equal ["ferro-url/ferro-url-0.16.0-arm64-darwin.gem"], kept
  end

  def test_release_files_fails_when_a_released_gem_this_job_built_has_no_file
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "pkg"))
      output = File.join(dir, "output")
      env = { "RELEASES" => "ferro-url/v0.16.0", "GEMS" => "url", "GITHUB_OUTPUT" => output }
      text, status = Open3.capture2e(env, "bash", File.join(ROOT, ".github/scripts/release-files.sh"), chdir: dir)

      refute_predicate status, :success?
      assert_includes text, "no precompiled gem of ferro-url"
    end
  end

  # The container's root owns what the container creates, and the job's
  # next step, which keeps the released gems' files in tmp/, runs as the
  # runner's user. So the runner makes tmp/ before the container starts.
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

  # Whether +name+ needs +other+, directly or through the jobs it needs.
  private def below?(name, other)
    Array(@jobs.fetch(name)["needs"]).any? { |need| need == other || below?(need, other) }
  end

  private def choose_gems(ref_type, ref_name, built: "")
    choose(ref_type, ref_name, built:).fetch("gems")
  end

  # The choose step's outputs, by name, for a run of the ref given, whose
  # select step listed +built+ and whose version job gave +versions+, or
  # nothing, as on a tag's run or a run that skipped the job.
  private def choose(ref_type, ref_name, built: "", versions: nil)
    script = @jobs.fetch("choose_gems").fetch("steps").find { |step| step["id"] == "choose" }.fetch("run")
    Dir.mktmpdir do |dir|
      output = File.join(dir, "output")
      File.write(output, "")
      env = { "REF_TYPE" => ref_type, "REF_NAME" => ref_name, "BUILT" => built, "VERSIONS" => versions, "GITHUB_OUTPUT" => output }
      _, status = Open3.capture2e(env, "bash", "-ec", script)

      assert_predicate status, :success?
      File.read(output).lines(chomp: true).to_h { |line| line.split("=", 2) }
    end
  end

  # What .github/scripts/release-files.sh keeps of the gem files in pkg/,
  # by path under tmp/release/, and what it writes to GITHUB_OUTPUT, when
  # this job built +gems+ and the run releases +releases+.
  private def release_files(releases:, gems:, pkg:)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "pkg"))
      pkg.each { |name| File.write(File.join(dir, "pkg", name), name) }
      output = File.join(dir, "output")
      File.write(output, "")
      env = { "RELEASES" => releases, "GEMS" => gems, "GITHUB_OUTPUT" => output }
      text, status = Open3.capture2e(env, "bash", File.join(ROOT, ".github/scripts/release-files.sh"), chdir: dir)

      assert_predicate status, :success?, text
      release = File.join(dir, "tmp/release")
      kept = Dir.glob("**/*", base: release).select { |path| File.file?(File.join(release, path)) }
      [kept.sort, File.read(output)]
    end
  end
end
