# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "etc"
require "fileutils"
require "minitest"
require "rbconfig"

# Ends a test run that hangs, naming the test that did.
#
# The gem tests drive real system clipboards, and a call that never returns
# hangs the whole run with nothing printed: the test's name appears only
# once it finishes. A Windows run sat silent for 54 minutes that way, until
# CI cancelled the job. Each test runs under a limit (FERRO_TEST_TIMEOUT
# seconds, 60 by default). Tests that run in parallel are timed each by its
# own thread. Past the limit, a watchdog thread prints the name of every
# test that has run that long, with the backtrace of its thread, then every
# other Ruby thread's backtrace, and ends the process with a failure.
#
# A thread cannot help when a native call holds Ruby's global VM lock, as
# short clipboard calls do on macOS and Windows: no other Ruby thread runs
# until it returns. So a guard process, which needs no lock in this one,
# also watches, and kills this process GRACE seconds after the limit,
# naming the test.
#
# The test tasks load it before Minitest (Minitest::TestTask#test_prelude).
#
# It also holds the lock that keeps a test's child process, which holds a
# String of 2 GiB or more, from running beside another's, in any gem's
# tests (exclusive_memory). 2 GiB is the shortest String a 32-bit length
# cannot hold, so a shorter String would miss the boundary those tests
# check.
module TestWatchdog
  # Seconds a test may take.
  LIMIT = Float(ENV.fetch("FERRO_TEST_TIMEOUT", "60"))

  # How many times LIMIT a test has once it holds the memory lock. Its
  # child process, which holds a String of 2 GiB or more, takes as long as
  # the load stretches it: 2.9 s alone and 29 s beside four busy loops for
  # each hardware thread, as other work can load a machine
  # (setdef/Ferro#480); the gate's own load cost it 5 s at most. A hang in
  # it still ends the run, MEMORY_ALLOWANCE times later.
  MEMORY_ALLOWANCE = 4

  # Seconds between the watchdog thread's looks at the running tests. It
  # waits one more before it reports, so that a test that started a moment
  # after the first late one is named too.
  TICK = 0.5

  # Seconds the guard process waits beyond a test's limit for the watchdog
  # thread.
  GRACE = 15

  # The guard process's script (tasks/test_watchdog_guard.rb). A file
  # rather than -e, whose quoting differs on Windows.
  GUARD = File.expand_path("test_watchdog_guard.rb", __dir__)

  # The file whose lock each test that holds gigabytes takes: FERRO_MEMORY_LOCK,
  # or else one file for every gate the user runs on this computer, in any
  # checkout, since the pre-push hook's run on Ruby 4.0 has a checkout of
  # its own, and so does a gate in each clone or worktree. A lock in each
  # checkout let two gates run their gigabyte tests at once, and on macOS a
  # child of ferro-url's took 20 to 24 s, against 16 s alone
  # (setdef/Ferro#394). That file is in the folder Etc.systmpdir returns, /tmp on
  # Linux and a temporary folder of the user's on macOS and Windows, which
  # Ruby finds without reading HOME or TMPDIR, since two checkouts' runs can
  # set those differently. Every user on Linux shares /tmp, so the file's
  # name holds the user's ID: a second user's gate then makes a file of its
  # own, where opening the first user's would fail.
  MEMORY_LOCK = ENV.fetch("FERRO_MEMORY_LOCK") { File.join(Etc.systmpdir, "ferro-memory-#{Process.uid}.lock") }

  @running = {}
  @lock = Mutex.new

  class << self
    # Runs the block, which starts a child process that holds a String of
    # 2 GiB or more, while no other test process in the gate does the same:
    # it waits for the lock first and holds it until the block ends, which
    # ends with the child. The wait is not the test's time, so its clock
    # starts again once the lock is taken, with the longer limit
    # MEMORY_ALLOWANCE gives it.
    #
    # The child's limit needs the same allowance, or the child fails
    # before the watchdog does (setdef/Ferro#481). So the block gets
    # +child_limit+, the limit the child has when it holds megabytes,
    # times MEMORY_ALLOWANCE, and the child runs under that. A
    # +child_limit+ under LIMIT keeps the watchdog from ending the test
    # before the child's limit does. test/tasks/test_memory_child_limits.rb
    # fails for a gem's test that leaves the yielded limit unread.
    def exclusive_memory(child_limit, &)
      test = @lock.synchronize { @running.dig(Thread.current, 0) }
      FileUtils.mkdir_p(File.dirname(MEMORY_LOCK))
      File.open(MEMORY_LOCK, File::RDWR | File::CREAT, 0o644) do |file|
        unless file.flock(File::LOCK_EX | File::LOCK_NB)
          finished if test
          file.flock(File::LOCK_EX)
        end
        started(test, LIMIT * MEMORY_ALLOWANCE) if test
        yield(child_limit * MEMORY_ALLOWANCE)
      end
    end

    # Starts the guard process and the watchdog thread.
    def start
      reader, @guard = IO.pipe
      Process.detach(spawn(RbConfig.ruby, GUARD, Process.pid.to_s, GRACE.to_s, in: reader))
      reader.close
      @guard.sync = true
      Thread.new { watch }
    end

    # Marks +test+ as running on the calling thread from now, for +limit+
    # seconds at most.
    def started(test, limit = LIMIT)
      thread = Thread.current
      @lock.synchronize { @running[thread] = [test, monotonic, limit] }
      tell("start #{thread.object_id} #{limit} #{test}")
    end

    # Marks the test running on the calling thread as done.
    def finished
      thread = Thread.current
      @lock.synchronize { @running.delete(thread) }
      tell("done #{thread.object_id}")
    end

    private def tell(line)
      @guard.puts(line)
    rescue IOError, SystemCallError
      nil
    end

    private def watch
      loop do
        sleep TICK
        next if late_tests.empty?

        sleep TICK
        report(late_tests)
        exit!(1)
      end
    end

    # Prints each late test with its thread's backtrace, then the other
    # threads', and ends with a line naming each late test.
    # The tests that have run past LIMIT, as [thread, test, seconds].
    private def late_tests
      now = monotonic
      late = @lock.synchronize { @running.select { |_, (_, started, limit)| now - started > limit } }
      late.map { |thread, (test, started, limit)| [thread, test, now - started, limit] }
    end

    private def report(late)
      late.each do |thread, test, elapsed, limit|
        warn "\n❌ #{test} did not finish within #{limit.round} s (it has run #{format('%.1f', elapsed)} s). " \
          "Its thread:\n#{describe(thread)}"
      end
      warn "Ruby's other threads:"
      idle, busy = (Thread.list - late.map(&:first)).partition { |thread| idle_worker?(thread) }
      busy.each { |thread| warn describe(thread) }
      warn "(#{idle.size} idle Minitest workers, waiting for a test to run, not listed)"
      late.each { |_, test, _, limit| warn "❌ #{test} did not finish within #{limit.round} s." }
      $stderr.flush
    end

    private def describe(thread)
      "#{thread.inspect}\n  #{(thread.backtrace || ['(no backtrace)']).join("\n  ")}"
    end

    # Whether +thread+ is one of Minitest's parallel workers, asleep on
    # its queue. The pre-push hook shows only the end of a failed run's
    # output, which a line of each one's backtrace filled.
    private def idle_worker?(thread)
      trace = thread.backtrace || []
      trace.first.to_s.include?("Thread::Queue#pop") &&
        trace.any? { |frame| frame.include?("Minitest::Parallel::Executor#start") }
    end

    private def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end

  # Times each test, setup and teardown included.
  module Hooks
    # Starts the clock.
    def before_setup
      TestWatchdog.started("#{self.class}##{name}")
      super
    end

    # Stops the clock.
    def after_teardown
      super
    ensure
      TestWatchdog.finished
    end
  end
end

TestWatchdog.start
Minitest::Test.prepend(TestWatchdog::Hooks)
