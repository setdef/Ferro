# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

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
    FileUtils.rm_rf(@dir)
  end

  private def beside(source)
    Beside.new(@task, log: File.join(@dir, "tmp/tooling.log"), command: [RbConfig.ruby, "-e", source])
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

  # The task the child runs does nothing here once the child starts, so
  # it runs once, not twice.
  def test_the_task_does_nothing_in_this_process_once_the_child_starts
    @task.enhance(["prerequisite"])
    running = beside("").start

    assert_empty @task.actions
    assert_empty @task.prerequisites
    running.wait!(out: StringIO.new)
  end

  def test_waiting_for_a_child_never_started_does_nothing
    beside("exit 1").wait!(out: StringIO.new)
  end
end
