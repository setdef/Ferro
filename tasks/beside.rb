# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "fileutils"

# A rake task run in a child rake, beside the rake that starts it, which
# goes on with its other tasks meanwhile (doc/contributors/design/gate.md,
# "Checks that run beside the others"). What the child prints goes to a
# log, shown when the rake that started it waits for it, so the two runs'
# output does not interleave.
class Beside
  # Raised when the child fails.
  class Failure < StandardError; end

  # [task] The Rake::Task to run in the child; once the child starts, it
  #   does nothing in this rake.
  # [log] The file that takes what the child prints.
  # [command] What starts the child: a rake that runs +task+.
  def initialize(task, log:, command: [Gem.ruby, "-S", "rake", task.name])
    @task = task
    @log = log
    @command = command
  end

  # Starts the child, and leaves the task nothing to do here.
  def start
    FileUtils.mkdir_p(File.dirname(@log))
    @pid = Process.spawn(*@command, out: @log, err: %i[child out])
    @task.clear_actions.clear_prerequisites
    self
  end

  # Waits for the child, if it started, prints to +out+ what it printed,
  # and raises Failure unless it passed.
  def wait!(out: $stdout)
    return unless @pid

    _, status = Process.wait2(@pid)
    @pid = nil
    out.puts "#{@task.name}, run beside the other checks, printed:", File.read(@log)
    raise Failure, "#{@task.name} failed (#{status})" unless status.success?
  end
end
