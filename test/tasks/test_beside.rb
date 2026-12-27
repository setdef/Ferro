# frozen_string_literal: true

require "test_helper"
require "rake"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/beside"

# Tests the runner that has the pre-push gate run a task in a process of
# its own beside its other checks, with small Ruby scripts in place of
# the child rake.
class TestBeside < Minitest::Test
  def setup
    @dir = Dir.mktmpdir("beside")
    @task = Rake::Task.new("tooling", Rake::Application.new).enhance { raise "the task ran here, not beside" }
  end

  def teardown
    Beside.failed.clear
    FileUtils.rm_rf(@dir)
  end

  private def beside(source, slots: nil)
    Beside.new(@task, log: File.join(@dir, "tmp/tooling.log"), command: [RbConfig.ruby, "-e", source], slots:)
  end

  def test_a_passing_child_prints_what_it_printed_when_waited_for
    out = StringIO.new
    beside(%(puts "483 runs, 0 failures")).start.wait!(out:)

    assert_includes out.string, "483 runs, 0 failures"
    assert_includes out.string, "tooling"
  end

  def test_a_failing_child_fails_the_wait_after_printing_what_it_printed
    out = StringIO.new
    running = beside(%(warn "1 failures"; exit 3)).start

    error = assert_raises(Beside::Failure) { running.wait!(out:) }

    assert_includes out.string, "1 failures"
    assert_includes error.message, "tooling"
  end

  # The child runs while this process goes on: it waits for a file this
  # process writes only once start has returned.
  def test_start_returns_while_the_child_runs
    go = File.join(@dir, "go")
    running = beside(<<~RUBY).start
      deadline = Time.now + 30
      sleep 0.05 until File.exist?(#{go.dump}) || Time.now > deadline
      exit(File.exist?(#{go.dump}) ? 0 : 1)
    RUBY
    File.write(go, "")

    running.wait!(out: StringIO.new)
  end

  # The first child ends only when this process writes a file, well after
  # both have been started, and the second fails if it starts before the
  # first has ended.
  def test_children_that_share_one_slot_run_one_after_the_other
    go, ended = %w[go ended].map { |name| File.join(@dir, name) }
    slots = Beside.slots(1)
    first, second = [<<~RUBY, "exit(File.exist?(#{ended.dump}) ? 0 : 1)"].map do |source|
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
      sleep 0.05 until File.exist?(#{go.dump}) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      File.write(#{ended.dump}, "")
    RUBY
      beside(source, slots:).start
    end
    sleep 1
    File.write(go, "")

    Beside.wait_all!([first, second], out: StringIO.new)
  end

  # A child that waits for a slot starts while the rake runs its other
  # tasks, a compile among them, which changes the folder and the
  # environment of the whole process.
  def test_a_child_that_waits_for_a_slot_starts_in_the_folder_and_with_the_environment_of_its_start
    go = File.join(@dir, "go")
    slots = Beside.slots(1)
    first = beside(<<~RUBY, slots:).start
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
      sleep 0.05 until File.exist?(#{go.dump}) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    RUBY
    later = File.join(@dir, "later")
    Dir.mkdir(later)
    out = StringIO.new
    Dir.chdir(@dir) do
      second = Beside.new("second", log: "tmp/second.log", slots:,
        command: [RbConfig.ruby, "-e", "puts Dir.pwd, ENV['BESIDE_LATE'].inspect"]).start
      Dir.chdir(later) do
        ENV["BESIDE_LATE"] = "set"
        File.write(go, "")
        Beside.wait_all!([first, second], out:)
      end
    ensure
      ENV.delete("BESIDE_LATE")
    end

    assert_includes out.string, "#{File.realpath(@dir)}\nnil\n"
  end

  def test_a_failed_child_gives_its_slot_to_the_next
    slots = Beside.slots(1)
    children = ["exit 1", ""].map { |source| beside(source, slots:).start }

    assert_raises(Beside::Failure) { Beside.wait_all!(children, out: StringIO.new) }
    assert_equal 1, slots.size
  end

  def test_there_is_a_slot_for_each_four_processors_from_two_to_eight
    assert_equal [2, 2, 6, 8, 8], [1, 8, 24, 32, 64].map { |processors| Beside.slots_for(processors) }
  end

  # The task the child runs does nothing here once the child starts, so
  # it runs once, not twice.
  def test_the_task_does_nothing_in_this_process_once_the_child_starts
    @task.enhance(["prerequisite"])
    running = beside("").start

    assert_empty @task.actions
    assert_empty @task.prerequisites
    running.wait!(out: StringIO.new)
  end

  def test_the_child_gets_the_variables_it_is_given
    out = StringIO.new
    Beside.new(@task, log: File.join(@dir, "tmp/tooling.log"), command: [RbConfig.ruby, "-e", %(puts "shard \#{ENV['SHARD']}")],
      env: { "SHARD" => "2/3" }).start.wait!(out:)

    assert_includes out.string, "shard 2/3"
  end

  # A child can run in another folder, under a name no task here holds,
  # with its log where this process names it.
  def test_the_child_runs_in_the_folder_it_is_given_under_its_name
    out = StringIO.new
    there = File.join(@dir, "there")
    Dir.mkdir(there)
    Beside.new("options:time:large-dates", log: File.join(@dir, "tmp/options.log"), command: [RbConfig.ruby, "-e", "puts Dir.pwd"],
      chdir: there).start.wait!(out:)

    assert_includes out.string, "options:time:large-dates"
    assert_includes out.string, File.realpath(there)
  end

  # Split, the task runs in several children at once, each told its share
  # and writing a log of its own, and waiting for them prints every log.
  def test_a_split_task_runs_in_a_child_for_each_share_each_told_which
    out = StringIO.new
    children = Beside.split(@task, count: 3, variable: "SHARD", log: File.join(@dir, "tmp/tooling.log"),
      command: [RbConfig.ruby, "-e", %(puts "shard \#{ENV['SHARD']}")])
    Beside.wait_all!(children.each(&:start), out:)

    assert_equal ["0/3", "1/3", "2/3"], out.string.scan(%r{shard (\d/3)}).flatten
    assert_equal %w[tooling-1.log tooling-2.log tooling-3.log], Dir.children(File.join(@dir, "tmp")).sort
  end

  # One failed child fails the wait, once every child has ended, and the
  # output of each is printed.
  def test_waiting_for_split_children_waits_for_all_and_fails_if_one_failed
    out = StringIO.new
    children = Beside.split(@task, count: 3, variable: "SHARD", log: File.join(@dir, "tmp/tooling.log"),
      command: [RbConfig.ruby, "-e", %(puts "shard \#{ENV['SHARD']}"; exit(ENV["SHARD"] == "0/3" ? 4 : 0))])

    error = assert_raises(Beside::Failure) { Beside.wait_all!(children.each(&:start), out:) }

    assert_equal ["0/3", "1/3", "2/3"], out.string.scan(%r{shard (\d/3)}).flatten
    assert_includes error.message, "tooling"
  end

  def test_waiting_for_a_child_never_started_does_nothing
    beside("exit 1").wait!(out: StringIO.new)
  end

  # A rake that waits for its lanes prints each one's output as it comes,
  # and the checks after a failed lane print more, so the failure is far
  # from the end of the run, where the hook shows what is left of a log.
  # Reported last, a failed lane is what the run ends with.
  def test_a_failed_child_is_reported_last_with_its_output_but_not_its_warnings
    running = beside(<<~RUBY).start
      puts "a.rb:1: warning: noise"
      puts "1) Error: the failing test"
      exit 1
    RUBY
    assert_raises(Beside::Failure) { running.wait!(out: StringIO.new) }
    out = StringIO.new
    Beside.report(out:)

    assert_includes out.string, "#{Beside::REPORT_HEADING}\n"
    assert_includes out.string, "tooling"
    assert_includes out.string, "1) Error: the failing test"
    refute_includes out.string, "noise"
  end

  def test_nothing_is_reported_when_no_child_failed
    beside(%(puts "all well")).start.wait!(out: StringIO.new)
    out = StringIO.new
    Beside.report(out:)

    assert_empty out.string
  end
end
