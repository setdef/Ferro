# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/gate_answers"

# The test tasks sort each gem's desktop tests and slow tests from the
# rest (docs/contributors/design/gate.md, "The desktop tests" and "The slow
# tests"): the core tasks never run a file in a gem's test/desktop/ or
# test/slow/, and take FERRO_DESKTOP from their test processes; the desktop
# tasks run only the first, and only when FERRO_DESKTOP is 1, which the
# gate sets before any test runs; and the slow tasks run only the second,
# unless FERRO_FAST_TIER is 1, which only the pre-push hook's task sets.
# A script asks the real Rakefile for every test (desktop_questions.rb),
# before the tooling's tests start (GateAnswers).
class TestDesktopTasks < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The kinds of a gem's tests that live in a folder of their own.
  FOLDERS = %w[slow desktop].freeze

  def self.answers
    @answers ||= GateAnswers.of(ROOT, GateAnswers::DESKTOP)
  end

  private def answers
    self.class.answers
  end

  # The files each Minitest task in +names+ runs, from the command its
  # :cmd task prints, by name.
  private def files_of(names)
    answers.fetch("commands").slice(*names).transform_values do |command|
      command.scan(/require "([^"]+)"/).flatten - ["tasks/test_watchdog", "tasks/desktop", "minitest/autorun"]
    end
  end

  private def gems_with(kind)
    Tracked.files(ROOT, "gems/*/test/#{kind}/**/test_*.rb").map { |path| path.split("/")[1] }.uniq.sort
  end

  private def gems_with_desktop_tests
    gems_with("desktop")
  end

  # Loading the Rakefile takes longer than a test's limit on a busy
  # machine, so rake asks before any test starts.
  def test_rake_asks_these_questions_before_the_tooling_s_tests_start
    assert_includes GateAnswers::ALL, GateAnswers::DESKTOP
  end

  def test_some_gem_has_desktop_tests_and_some_slow_tests
    refute_empty gems_with_desktop_tests
    refute_empty gems_with("slow")
  end

  def test_the_core_tasks_run_every_test_file_but_the_desktop_and_slow_ones
    refute_empty Tracked.gem_dirs(ROOT)
    # One git for every gem's files: one for each gem and folder took 9 s on
    # an idle machine, and the test has 60 (gate.md, "Tests under the hook's
    # load").
    tests = Tracked.files(ROOT, "gems/*/test/**/test_*.rb")
    expected = {}
    Tracked.gem_dirs(ROOT).each do |dir|
      gem = File.basename(dir)
      all = tests.grep(%r{\A#{dir}/test/})
      apart = FOLDERS.to_h { |kind| [kind, all.grep(%r{\A#{dir}/test/#{kind}/})] }
      expected["test:ruby:core:#{gem}"] = all - apart.values.flatten
      apart.each { |kind, files| expected["test:ruby:#{kind}:#{gem}"] = files unless files.empty? }
    end

    asked = files_of(expected.keys)

    assert_equal expected.keys.sort, asked.keys.sort
    asked.each { |name, files| assert_equal expected.fetch(name), files.sort, name }
  end

  def test_no_core_task_reaches_a_desktop_task
    reached = answers.fetch("core_reaches")

    assert_includes reached, "test:ruby:core:arboard"
    assert_empty reached.grep(/desktop/)
  end

  def test_a_desktop_task_runs_nothing_without_the_variable_and_says_why
    names = gems_with_desktop_tests.map { |gem| "test:ruby:desktop:#{gem}" }

    assert_equal names.sort, answers.fetch("without").keys.sort
    answers.fetch("without").each do |name, (commands, printed)|
      gem = name.delete_prefix("test:ruby:desktop:")
      assert_empty commands, gem
      assert_includes printed, "test:desktop:#{gem}: skipped, since its tests would use this session's desktop " \
        "(set FERRO_DESKTOP=1 to run them; the gate does)"
    end
  end

  def test_with_the_variable_a_desktop_task_gives_it_to_its_test_process
    names = gems_with_desktop_tests.map { |gem| "test:ruby:desktop:#{gem}" }

    assert_equal names.sort, answers.fetch("with").keys.sort
    answers.fetch("with").each do |name, (commands, _)|
      assert_equal 1, commands.size, name
      env, *argv = commands.first
      command = argv.join(" ")
      assert_equal "1", env.fetch("FERRO_DESKTOP")
      assert_includes command, "Desktop.skip_each_test_without_a_session"
    end
  end

  def test_a_core_task_takes_the_variable_from_its_test_process
    commands, = answers.fetch("core")

    assert_equal 1, commands.size
    env, *argv = commands.first
    command = argv.join(" ")
    assert_nil env.fetch("FERRO_DESKTOP")
    refute_includes command, "Desktop.skip_each_test_without_a_session"
  end

  def test_the_gate_lets_the_desktop_tests_run_before_anything_else
    first = answers.fetch("first")
    set = answers.fetch("allowed")

    first.each { |name, prerequisite| assert_equal "test:allow_desktop", prerequisite, name }
    assert_operator first.size, :>, 1
    assert_equal "1", set
  end

  def test_each_gem_task_runs_its_core_tests_then_its_desktop_tests
    prerequisites = answers.fetch("arboard")

    assert_equal %w[test:core:arboard test:desktop:arboard], prerequisites
  end

  # rake test, and so the gate and CI, run the slow tests with the rest.
  def test_rake_test_and_each_gem_task_run_the_slow_tests_after_the_core_ones
    assert_equal %w[test:core test:slow test:desktop], answers.fetch("test")
    gems_with("slow").each do |gem|
      prerequisites = answers.fetch("each_gem").fetch("test:#{gem}")

      assert_equal ["test:core:#{gem}", "test:slow:#{gem}"], prerequisites.first(2), gem
    end
  end

  def test_a_slow_task_runs_its_tests_without_the_variable
    refute_empty answers.fetch("slow")
    answers.fetch("slow").each do |name, (commands, _)|
      assert_equal 1, commands.size, name
      env, = commands.first
      assert_nil env.fetch("FERRO_DESKTOP"), name
    end
  end

  # The fixtures that a run's gems compile share Cargo's intermediate output
  # (tasks/fixture_builds.rb), so each test process gets the one folder.
  def test_every_test_process_a_rake_starts_gets_the_one_folder_for_its_fixtures_builds
    runs = [answers.fetch("core"), *answers.fetch("with").values, *answers.fetch("slow").values]
    folders = runs.map { |commands, _| commands.first.first.fetch("CARGO_BUILD_BUILD_DIR") }

    assert_operator folders.size, :>, 2
    assert_equal 1, folders.uniq.size
  end

  def test_a_slow_task_runs_nothing_with_the_variable_and_says_why
    answers.fetch("fast_slow").each do |name, (commands, printed)|
      gem = name.delete_prefix("test:ruby:slow:")
      assert_empty commands, gem
      assert_includes printed, "test:slow:#{gem}: skipped, since its tests take longer than the pre-push hook has " \
        "(FERRO_FAST_TIER=1); CI runs them"
    end
  end

  # Only the pre-push hook's task leaves the slow tests out, so every
  # task CI runs, the gate's whole run and its parts among them, runs them
  # (docs/contributors/design/gate.md, "The slow tests").
  def test_only_the_hook_s_task_leaves_the_slow_tests_out
    assert_equal "1", answers.fetch("fast_tier")
    assert_equal %w[gate:affected], answers.fetch("fast")
    Dir[File.join(ROOT, ".github/workflows/*.yml")].each { |path| refute_includes File.read(path), "FERRO_FAST_TIER", path }
  end
end
