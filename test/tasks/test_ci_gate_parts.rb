# frozen_string_literal: true

require "test_helper"
require "yaml"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/gate_part"
require_relative "../../tasks/macos_checks"

# Tests that each of CI's Linux and Windows gate jobs takes a part of the
# gate, that each system's jobs on one Ruby take enough parts that none of
# them passes its limits on a runner 1.7 times slower than usual
# (docs/contributors/design/gate.md, "Parts of the gate"), and that a run
# holds one macOS job, with room for what it runs ("The macOS job").
class TestCiGateParts < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The gate step's minutes in the run gate.md's "Parts of the gate"
  # measured, for each system: what a part does once, whichever gems it
  # takes; the tooling's tests, which the parts share out; compiling and
  # packaging each gem of the part and each gem those need; and the other
  # checks of each gem of the part that only holds a library
  # (FerroGem#library_only?), and of each other gem, or the repository's.
  GATE_MINUTES = {
    "ubuntu-latest" => { once: 1.0, tooling: 3.2, compiled: 0.05, library: 0.25, other: 2.5 },
    "windows-latest" => { once: 2.0, tooling: 18.0, compiled: 0.12, library: 1.0, other: 4.5 },
  }.freeze

  # The macOS job's minutes in the run gate.md's "The macOS job" measured:
  # for each gem that only holds a library, its compile, tests, Clippy, and
  # packaging check; for each other gem; for each option set; and for the
  # setup and the tooling's tests.
  MACOS_MINUTES = { library: 0.35, other: 1.5, set: 2.2, setup: 2.0 }.freeze

  # How much slower than usual a runner may be, and every job still pass
  # (setdef/Ferro#490).
  SLOWER = 1.7

  # Each platform's precompiled build in the runs gate.md's "The precompiled
  # builds" measured: minutes for each gem of either kind that the
  # choose_gems job lists, and minutes for the job's setup before the build.
  PRECOMPILED_MINUTES = {
    "x86_64-linux-gnu" => { library: 0.25, other: 1.0, setup: 4.0 },
    "aarch64-linux-gnu" => { library: 0.16, other: 0.6, setup: 3.0 },
    "x64-mingw-ucrt" => { library: 0.56, other: 1.6, setup: 5.0 },
    "aarch64-mingw-ucrt" => { library: 0.64, other: 1.65, setup: 5.0 },
    "arm64-darwin" => { library: 0.33, other: 0.97, setup: 3.0 },
  }.freeze

  def setup
    @gate = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).dig("jobs", "gate")
    @all = combinations(@gate.dig("strategy", "matrix"))
    @jobs = @all.reject { |job| job.fetch("os") == "macos-latest" }
    @macos = @all.select { |job| job.fetch("os") == "macos-latest" }
  end

  def test_each_system_and_ruby_takes_the_gate_in_parts_which_between_them_are_whole
    @jobs.group_by { |job| job.values_at("os", "ruby") }.each do |(os, ruby), jobs|
      counts = jobs.map { |job| job.fetch("parts") }.uniq

      assert_equal 1, counts.size, "#{os}, Ruby #{ruby}: #{counts.inspect}"
      assert_equal Array.new(counts.first) { |index| index }, jobs.map { |job| job.fetch("part") }.sort, "#{os}, Ruby #{ruby}"
    end
    assert_equal GATE_MINUTES.keys.product(%w[4.0 4.1]).sort, @jobs.map { |job| job.values_at("os", "ruby") }.uniq.sort
  end

  # Each part, on a slow runner, ends within the limit of the step that
  # runs the gate.
  def test_each_part_of_the_gate_ends_within_its_step_s_limit_on_a_slow_runner
    limit = gate_steps.map { |step| step.fetch("timeout-minutes") }.min
    @jobs.uniq { |job| job.values_at("os", "part") }.each do |job|
      os, index, parts = job.values_at("os", "part", "parts")
      part = GatePart.new("#{index}/#{parts}", gems: FERRO_GEMS)
      figures = GATE_MINUTES.fetch(os)
      compiled = part.gems.flat_map(&:with_needed).uniq.size
      minutes = figures.fetch(:once) + (figures.fetch(:tooling) / parts) + (figures.fetch(:compiled) * compiled) +
        minutes_of(part.gems, figures)
      minutes += figures.fetch(:other) if part.repository?

      assert_operator minutes * SLOWER, :<=, limit,
        "#{os}'s part #{index}/#{parts} takes #{part.gems.size} gems and compiles #{compiled}, #{minutes.round(1)} minutes: add a part " \
          "(docs/contributors/design/gate.md, \"Parts of the gate\")"
    end
  end

  # Only the macOS job builds precompiled gems, after its checks, so no
  # Linux or Windows part shares its 60 minutes with a build.
  def test_only_the_macos_job_builds_precompiled_gems
    assert_equal [["macos-latest", "arm64-darwin"]], @all.filter_map { |job| [job["os"], job["precompiled"]] if job["precompiled"] }
  end

  # The part reaches the rake task through the same argument on every
  # system.
  def test_each_gate_step_hands_its_part_to_gate_since
    assert_equal 2, gate_steps.size
    gate_steps.each do |step|
      assert_equal "${{ format('gate:since[{0},{1}/{2}]', needs.choose_gems.outputs.bases, matrix.part, matrix.parts) }}",
        step.dig("env", "GATE")
      assert_equal 45, step.fetch("timeout-minutes")
    end
  end

  # The Wayland pass on Linux runs the tests of the gems of its part that can
  # reach a display server.
  def test_the_wayland_pass_takes_the_gems_of_its_part
    step = @gate.fetch("steps").find { |candidate| candidate.fetch("name", "").include?("Wayland") }

    assert_equal "${{ format('{0}/{1}', matrix.part, matrix.parts) }}", step.dig("env", "PART")
    assert_equal "${{ needs.choose_gems.outputs.wayland }}", step.dig("env", "TESTED")
    assert_includes step.fetch("if"), "needs.choose_gems.outputs.wayland != ''"
    assert step.fetch("run").start_with?(%(TESTED=$(bundle exec ruby tasks/gate_part.rb "$PART" $TESTED)\n))
  end

  def test_each_part_is_named_and_keeps_a_cargo_cache_of_its_own
    assert_includes @gate.fetch("name"), "matrix.part"
    cache = @gate.fetch("steps").find { |step| step.fetch("uses", "").start_with?("Swatinem/rust-cache") }

    assert_includes cache.dig("with", "key"), "matrix.part"
    assert_includes cache.dig("with", "key"), "matrix.parts"
  end

  # Every macOS runner a run of any workflow can hold: one job, the gate's
  # macOS job, whatever the run changed (setdef/Ferro#490).
  def test_every_workflow_holds_one_macos_runner_at_most
    runners = Dir[File.join(ROOT, ".github/workflows/*.yml")].sum do |path|
      YAML.safe_load_file(path).fetch("jobs").sum do |_, job|
        matrix = job.dig("strategy", "matrix")
        rows = matrix.is_a?(Hash) ? jobs_of(matrix) : [{}]
        # An expression in runs-on picks among the matrix's values or Linux.
        named = job["runs-on"].to_s.include?("${{") ? [] : [job["runs-on"]]
        rows.count { |row| [*named, *row.values].any? { |value| value.to_s.include?("macos") } }
      end
    end

    assert_equal 1, runners
    assert_equal [{ "os" => "macos-latest", "ruby" => "4.1", "part" => 0, "parts" => 1, "precompiled" => "arm64-darwin" }], @macos
  end

  # A run whose changes reach no check only macOS can show, and that builds
  # no arm64-darwin gem, starts no Mac: its macOS job runs on Linux with
  # every gate step skipped.
  def test_the_macos_job_runs_on_linux_when_the_run_calls_for_no_mac
    assert_includes @gate.fetch("runs-on"), "matrix.os == 'macos-latest' && needs.choose_gems.outputs.macos != 'true'"
    assert_includes @gate.dig("env", "CHECKS"), "needs.choose_gems.outputs.macos == 'true'"
  end

  def test_the_macos_job_runs_the_checks_only_macos_can_show_since_each_gem_s_base
    step = @gate.fetch("steps").find { |candidate| candidate["run"].to_s.include?("gate:macos") }

    assert_equal "${{ needs.choose_gems.outputs.bases }}", step.dig("env", "BASES")
    assert_equal %(bundle exec rake "gate:macos[$BASES]"), step.fetch("run")
    assert_equal "env.CHECKS == 'true' && runner.os == 'macOS'", step.fetch("if")
  end

  # One macOS job runs a run's every check only macOS can show, so it has
  # no parts to add: a gem added past its room fails this test, and the
  # job's limits rise, or what it runs is cut (gate.md, "The macOS job").
  def test_the_macos_job_has_room_for_a_run_that_checks_every_gem_on_a_slow_runner
    sets = FERRO_GEMS.reject { |each| MacosChecks::LINKED_ONLY.include?(each.short_name) }
      .sum { |each| each.option_sets_on(MacosChecks::PLATFORM).size }
    checked = FERRO_GEMS.select { |each| each.built_on?(MacosChecks::PLATFORM) }
    minutes = minutes_of(checked, MACOS_MINUTES) + (MACOS_MINUTES.fetch(:set) * sets) + MACOS_MINUTES.fetch(:setup)
    step = @gate.fetch("steps").find { |candidate| candidate["run"].to_s.include?("gate:macos") }

    assert_operator minutes * SLOWER, :<=, step.fetch("timeout-minutes"),
      "the macOS job's #{checked.size} gems and #{sets} option sets take #{minutes.round(1)} minutes " \
        "(docs/contributors/design/gate.md, \"The macOS job\")"
    assert_includes @gate.fetch("timeout-minutes"), "matrix.os == 'macos-latest' && 180"
  end

  # The choose_gems job's list of the gems with precompiled gems, which its
  # step writes as a loop. A gem's precompiled gem installs only beside those
  # of the gems it needs, so theirs come first (repository.md, "Precompiled
  # gems").
  def test_the_list_of_gems_with_precompiled_gems_has_each_once_after_the_gems_it_needs
    listed = precompiled_gems
    known = FERRO_GEMS.to_h { |each| [each.short_name, each] }

    refute_empty listed
    assert_empty listed.tally.select { |_, times| times > 1 }.keys, "listed more than once"
    assert_empty listed - known.keys
    early = listed.each_with_index.flat_map { |name, place| (known.fetch(name).needs - listed.first(place)).map { |need| "#{name} before #{need}" } }

    assert_empty early
  end

  # Every gem the choose_gems job lists builds on every platform when what
  # changed reaches them all, as a change to ferro-std does, so each
  # platform's build has room for all of them on a slow runner: in the
  # precompiled job, the job's limit; in the macOS job, what its limit
  # leaves after the step of its checks (gate.md, "The precompiled builds").
  def test_each_precompiled_build_has_room_for_every_listed_gem_on_a_slow_runner
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    listed = precompiled_gems
    job = workflow.dig("jobs", "precompiled")
    assert_match(/\A\$\{\{ startsWith\(matrix\.runner, 'windows'\) && \d+ \|\| \d+ \}\}\z/, job.fetch("timeout-minutes"))
    long, short = job.fetch("timeout-minutes").scan(/\d+/).map(&:to_i)
    rooms = job.dig("strategy", "matrix", "include").to_h do |entry|
      [entry.fetch("platform"), entry.fetch("runner").start_with?("windows") ? long : short]
    end
    step = @gate.fetch("steps").find { |candidate| candidate["run"].to_s.include?("gate:macos") }
    rooms["arm64-darwin"] = @gate.fetch("timeout-minutes")[/macos-latest' && (\d+)/, 1].to_i - step.fetch("timeout-minutes")

    gems = FERRO_GEMS.select { |each| listed.include?(each.short_name) }
    assert_equal PRECOMPILED_MINUTES.keys.sort, rooms.keys.sort
    PRECOMPILED_MINUTES.each do |platform, minutes|
      needed = (minutes_of(gems, minutes) + minutes.fetch(:setup)) * SLOWER

      assert_operator needed, :<=, rooms.fetch(platform),
        "#{platform}'s build of #{listed.size} gems takes #{needed.round(1)} minutes on a slow runner " \
          "(docs/contributors/design/gate.md, \"The precompiled builds\")"
    end
  end

  # The short names the choose_gems job's loop lists, in its order.
  private def precompiled_gems
    steps = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).dig("jobs", "choose_gems", "steps")
    steps.filter_map { |step| step["run"] }.join[/for gem in (std [^;]+); do/, 1].split
  end

  # The minutes that +gems+ take by +figures+, by the kind of each.
  private def minutes_of(gems, figures)
    gems.sum { |each| figures.fetch(each.library_only? ? :library : :other) }
  end

  # The steps of the gate job that run the gate, one for Linux and one for
  # Windows.
  private def gate_steps
    @gate.fetch("steps").select { |step| step.dig("env", "GATE") }
  end

  # The jobs a matrix makes: those of its include entries alone where it
  # has no axes, as actions/runner's MatrixBuilder.cs makes them.
  private def jobs_of(matrix)
    matrix.except("include", "exclude").empty? ? matrix.fetch("include") : combinations(matrix)
  end

  # The jobs a matrix makes, as GitHub makes them: every combination of its
  # axes, less each one an exclude entry matches, then each include entry's
  # keys added to every combination whose axes it matches, or a job of its
  # own where it matches none (actions/runner, MatrixBuilder.cs).
  private def combinations(matrix)
    axes = matrix.except("include", "exclude")
    jobs = axes.values.inject([[]]) { |rows, values| rows.product(values).map { |row, value| row + [value] } }
      .map { |row| axes.keys.zip(row).to_h }
    jobs.reject! { |job| matrix.fetch("exclude", []).any? { |entry| entry <= job } }
    matrix.fetch("include", []).each do |entry|
      matching = jobs.select { |job| entry.slice(*axes.keys) <= job }
      matching.empty? ? jobs << entry : matching.each { |job| job.merge!(entry) { |_, mine, _| mine } }
    end
    jobs
  end
end
