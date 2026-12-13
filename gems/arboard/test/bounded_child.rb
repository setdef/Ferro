# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "open3"

# Runs a child process under a time limit, and past it reports what the
# child was doing before it ends the child.
#
# A test that runs a child under Open3.capture2e hangs with the child when
# the child does, and the test watchdog sees only the runner's own threads
# (tasks/test_watchdog.rb). Past the limit, on Linux, the report lists each
# thread of the child with its state, the kernel function it waits in, and
# its system call, from /proc, then sends the child SIGSEGV, which makes
# Ruby print every thread's and Ractor's backtrace and its C stack
# (Ruby's crash report) before it exits.
module BoundedChild
  # Seconds the child gets to print its crash report, after SIGSEGV.
  GRACE = 10

  # Under `bundle exec` a Ruby child loads bundler/setup first, which takes half
  # a second on an idle machine and longer beside the option sets' builds, past
  # the two seconds these children get. They run only core Ruby, so they start
  # without it.
  RUBY_ALONE = { "RUBYOPT" => "--disable-gems" }.freeze

  # Runs +command+ and returns its exit status and its output. A child that
  # runs past +limit+ seconds gets a status of +nil+, and its output ends
  # with the report. Yields the child's process ID once it starts.
  def self.run(*command, limit:)
    spawn_options = Gem.win_platform? ? {} : { rlimit_core: 0 }
    Open3.popen2e(*command, **spawn_options) do |input, output, waiter|
      yield waiter.pid if block_given?
      input.close
      reader = Thread.new { output.read }
      return [waiter.value, reader.value] if waiter.join(limit)

      report = "did not finish within #{limit} s\n#{threads(waiter.pid)}"
      end_child(waiter)
      [nil, "#{reader.value}#{report}"]
    end
  end

  # One line for each thread of the process, as /proc tells it, or nothing
  # where there is no /proc.
  def self.threads(pid)
    Dir.glob("/proc/#{pid}/task/*").map do |task|
      state = proc_file(task, "stat")[/\) (\S)/, 1]
      format("thread %s %s state=%s wchan=%s syscall=%s\n", File.basename(task), proc_file(task, "comm"), state,
        proc_file(task, "wchan"), proc_file(task, "syscall"))
    end.join
  end
  private_class_method :threads

  # A file of a thread's /proc folder, or "?" when it ended or hides it.
  def self.proc_file(task, name)
    File.read(File.join(task, name)).strip
  rescue SystemCallError
    "?"
  end
  private_class_method :proc_file

  # SIGSEGV where Ruby answers it with a report (Linux; elsewhere a crash
  # opens the system's own reporter), then SIGKILL if the child still runs.
  def self.end_child(waiter)
    if RUBY_PLATFORM.include?("linux")
      Process.kill("SEGV", waiter.pid)
      return if waiter.join(GRACE)
    end
    Process.kill("KILL", waiter.pid)
    waiter.join
  rescue Errno::ESRCH
    nil
  end
  private_class_method :end_child
end
