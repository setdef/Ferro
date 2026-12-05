# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "json"
require "open3"
require "rbconfig"
require_relative "../../tasks/test_shard"

# The test tasks sort each gem's desktop tests from the rest (docs/contributors/design/gate.md, "The desktop tests"):
# the core tasks never run a file in a gem's test/desktop/ and take
# FERRO_DESKTOP from their test processes; the desktop tasks run only those
# files, and only when FERRO_DESKTOP is 1; and the gate sets it before any
# test runs. One child rake loads the real Rakefile for every test, since a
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
    Rake::Task["test:allow_desktop"].invoke
    answers["allowed"] = ENV["FERRO_DESKTOP"]
    print "\n", JSON.generate(answers)
  RUBY

  # The tasks of each gem's Ruby tests, by kind, from the files git tracks.
  def self.minitest_tasks
    Tracked.gem_dirs(ROOT).flat_map do |dir|
      gem = File.basename(dir)
      desktop = Tracked.files(ROOT, "#{dir}/test/desktop/**/test_*.rb")
      ["test:ruby:core:#{gem}", *("test:ruby:desktop:#{gem}" unless desktop.empty?)]
    end
  end

  def self.answers
    @answers ||= begin
      names = { "minitest" => minitest_tasks, "desktop" => minitest_tasks.grep(/\Atest:ruby:desktop:/) }
      output, errors, status = Open3.capture3({ "FERRO_DESKTOP" => nil }, RbConfig.ruby, "-e", CHILD,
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

  private def gems_with_desktop_tests
    Tracked.files(ROOT, "gems/*/test/desktop/**/test_*.rb").map { |path| path.split("/")[1] }.uniq.sort
  end

  def test_some_gem_has_desktop_tests
    refute_empty gems_with_desktop_tests
  end

  def test_the_core_tasks_run_every_test_file_but_the_desktop_ones
    refute_empty Tracked.gem_dirs(ROOT)
    expected = {}
    Tracked.gem_dirs(ROOT).each do |dir|
      gem = File.basename(dir)
      all = Tracked.files(ROOT, "#{dir}/test/**/test_*.rb")
      desktop = Tracked.files(ROOT, "#{dir}/test/desktop/**/test_*.rb")
      expected["test:ruby:core:#{gem}"] = (all - desktop).sort
      expected["test:ruby:desktop:#{gem}"] = desktop.sort unless desktop.empty?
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
      assert_equal({ "FERRO_DESKTOP" => "1" }, env)
      assert_includes command, "Desktop.skip_each_test_without_a_session"
    end
  end

  def test_a_core_task_takes_the_variable_from_its_test_process
    commands, = answers.fetch("core")

    assert_equal 1, commands.size
    env, *argv = commands.first
    command = argv.join(" ")
    assert_equal({ "FERRO_DESKTOP" => nil }, env)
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
end
