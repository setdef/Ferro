# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require_relative "termination"

# The guard process TestWatchdog starts (tasks/test_watchdog.rb). It reads
# "start <thread> <test>" and "done <thread>" lines on stdin, one pair for
# each test running on each thread, and kills the process ARGV[0] when a
# test outlives ARGV[1] seconds, which only happens when that process's own
# watchdog thread could not run. The kill is Termination's, so that the run
# waiting for that process fails on every system. It names every test that
# has outlived it. It exits when the pipe closes, that is, when the test
# process ends.
parent = Integer(ARGV.fetch(0))
limit = Float(ARGV.fetch(1))
running = {}
lock = Mutex.new
Thread.new do
  $stdin.each_line do |line|
    kind, thread, test = line.chomp.split(" ", 3)
    lock.synchronize do
      if kind == "start"
        running[thread] = [test, Time.now]
      else
        running.delete(thread)
      end
    end
  end
  exit
end
def late_tests(running, lock, limit)
  now = Time.now
  lock.synchronize { running.values.select { |_, started| now - started > limit } }
end

loop do
  sleep 1
  next if late_tests(running, lock, limit).empty?

  sleep 1
  now = Time.now
  late_tests(running, lock, limit).each do |test, started|
    warn "❌ #{test} did not finish within #{limit.round} s (it has run #{format('%.1f', now - started)} s), " \
      "and holds Ruby's VM lock; killing the test process"
  end
  Termination.kill(parent)
  exit 1
end
