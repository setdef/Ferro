# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "rbconfig"
require_relative "../../tasks/test_shard"

# The test tasks sort each gem's desktop tests and slow tests from the
# rest (docs/contributors/design/gate.md, "The desktop tests" and "The slow
# tests"): the core tasks never run a file in a gem's test/desktop/ or
# test/slow/, and take FERRO_DESKTOP from their test processes; the desktop
# tasks run only the first, and only when FERRO_DESKTOP is 1, which the
# gate sets before any test runs; and the slow tasks run only the second,
# unless FERRO_FAST_TIER is 1, which only the pre-push hook's task sets.
# One child rake loads the real Rakefile for every test, since a
# load takes seconds on Windows, with sh recording its commands in place of
# running them, and runs each task it asks about without its
# prerequisites, so nothing compiles or runs.
class TestDesktopTasks < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Every test reads one child's answers, so the tests run in one shard.
  TestShard.whole(self)

  # Answers each question below, given the task names to ask about as
  # JSON, and prints the answers as JSON. It reads what the tasks are
  # before it runs any, since running a task alone takes its
  # prerequisites away.
  CHILD = <<~'RUBY'
    require "rake"
    require "json"
    require "stringio"
    $commands = []
    Rake::FileUtilsExt.define_method(:sh) { |*command, **| $commands << command }
    Rake.application.init("rake", [])
    Rake.application.load_rakefile
    names = JSON.parse($stdin.read)
    printing = lambda do |&block|
      out = StringIO.new
      $stdout = out
      block.call
      out.string
    ensure
      $stdout = STDOUT
    end
    answers = {}

    seen = {}
    walk = lambda do |task|
      next if seen[task.name]

      seen[task.name] = true
      task.prerequisite_tasks.each(&walk)
    end
    walk.call(Rake::Task["test:core"])
    answers["core_reaches"] = seen.keys
    answers["arboard"] = Rake::Task["test:arboard"].prerequisites.dup
    answers["test"] = Rake::Task["test"].prerequisites.dup
    answers["each_gem"] = Rake::Task.tasks.map(&:name).grep(/\Atest:[a-z0-9_]+\z/).to_h do |name|
      [name, Rake::Task[name].prerequisites.dup]
    end
    # The tasks that set FERRO_FAST_TIER before they run: those whose
    # prerequisites reach test:fast_tier.
    answers["fast"] = Rake::Task.tasks.select do |task|
      reached = {}
      reach = lambda do |each|
        next if reached[each.name]

        reached[each.name] = true
        each.prerequisite_tasks.each(&reach)
      end
      task.prerequisite_tasks.each(&reach)
      reached.key?("test:fast_tier")
    end.map(&:name)
    answers["first"] = ["default", *Rake::Task.tasks.map(&:name).grep(/\Agate:/)].to_h do |name|
      [name, Rake::Task[name].prerequisites.first]
    end
    answers["commands"] = names.fetch("minitest").to_h { |name| [name, printing.call { Rake::Task["#{name}:cmd"].invoke }] }

    # Runs the task alone with FERRO_DESKTOP set to +desktop+, and answers
    # the commands it ran (each the environment, then the command) and
    # what it printed.
    alone = lambda do |name, desktop|
      ENV["FERRO_DESKTOP"] = desktop
      task = Rake::Task[name]
      task.clear_prerequisites
      task.reenable
      $commands.clear
      printed = printing.call { task.invoke }
      [$commands.dup, printed]
    end
    answers["without"] = names.fetch("desktop").to_h { |name| [name, alone.call(name, nil)] }
    answers["with"] = names.fetch("desktop").to_h { |name| [name, alone.call(name, "1")] }
    answers["core"] = alone.call("test:ruby:core:arboard", "1")
    ENV["FERRO_DESKTOP"] = nil
    answers["slow"] = names.fetch("slow").to_h { |name| [name, alone.call(name, nil)] }
    ENV["FERRO_FAST_TIER"] = "1"
    answers["fast_slow"] = names.fetch("slow").to_h { |name| [name, alone.call(name, nil)] }
    ENV["FERRO_FAST_TIER"] = nil

    ENV["FERRO_DESKTOP"] = nil
    Rake::Task["test:allow_desktop"].invoke
    answers["allowed"] = ENV["FERRO_DESKTOP"]
    Rake::Task["test:fast_tier"].invoke
    answers["fast_tier"] = ENV["FERRO_FAST_TIER"]
    print "\n", JSON.generate(answers)
  RUBY

  # The kinds of a gem's tests that live in a folder of their own.
  FOLDERS = %w[slow desktop].freeze

  # The tasks of each gem's Ruby tests, by kind, from the files git tracks.
  def self.minitest_tasks
    Tracked.gem_dirs(ROOT).flat_map do |dir|
      gem = File.basename(dir)
      kinds = FOLDERS.reject { |kind| Tracked.files(ROOT, "#{dir}/test/#{kind}/**/test_*.rb").empty? }
      ["test:ruby:core:#{gem}", *kinds.map { |kind| "test:ruby:#{kind}:#{gem}" }]
    end
  end

  def self.answers
    @answers ||= begin
      names = { "minitest" => minitest_tasks }
      FOLDERS.each { |kind| names[kind] = minitest_tasks.grep(/\Atest:ruby:#{kind}:/) }
      output, errors, status = Open3.capture3({ "FERRO_DESKTOP" => nil, "FERRO_FAST_TIER" => nil }, RbConfig.ruby, "-e", CHILD,
        stdin_data: JSON.generate(names), chdir: ROOT)
      raise "the child rake failed: #{errors}" unless status.success?

      JSON.parse(output.rpartition("\n").last)
    end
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

  def test_some_gem_has_desktop_tests_and_some_slow_tests
    refute_empty gems_with_desktop_tests
    refute_empty gems_with("slow")
  end

  def test_the_core_tasks_run_every_test_file_but_the_desktop_and_slow_ones
    refute_empty Tracked.gem_dirs(ROOT)
    expected = {}
    Tracked.gem_dirs(ROOT).each do |dir|
      gem = File.basename(dir)
      all = Tracked.files(ROOT, "#{dir}/test/**/test_*.rb")
      apart = FOLDERS.to_h { |kind| [kind, Tracked.files(ROOT, "#{dir}/test/#{kind}/**/test_*.rb")] }
      expected["test:ruby:core:#{gem}"] = (all - apart.values.flatten).sort
      apart.each { |kind, files| expected["test:ruby:#{kind}:#{gem}"] = files.sort unless files.empty? }
    end

    files_of(expected.keys).each { |name, files| assert_equal expected.fetch(name), files.sort, name }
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
