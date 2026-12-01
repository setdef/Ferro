# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "fileutils"

# A rake task's work run in a child process, a rake or the command the
# task would run, beside the rake that starts it, which goes on with its
# other tasks meanwhile (doc/contributors/design/gate.md,
# "Checks that run beside the others"). What the child prints goes to a
# log, shown when the rake that started it waits for it, so the two runs'
# output does not interleave.
class Beside
  # Raised when the child fails.
  class Failure < StandardError; end

  # +count+ children that run +task+ between them, each given
  # <tt>variable=INDEX/COUNT</tt>, with INDEX from 0, as TestShard reads
  # it, and a log of its own: +log+'s name with -1, -2, and so on before
  # its extension. The other arguments are #new's.
  def self.split(task, count:, variable:, log:, **)
    extension = File.extname(log)
    (0...count).map do |index|
      new(task, log: "#{log.delete_suffix(extension)}-#{index + 1}#{extension}", env: { variable => "#{index}/#{count}" }, **)
    end
  end

  # Waits for every one of +children+, prints to +out+ what each printed,
  # and raises Failure, once all have ended, unless every one passed.
  def self.wait_all!(children, out: $stdout)
    failures = children.filter_map do |child|
      child.wait!(out:)
      nil
    rescue Failure => e
      e.message
    end
    raise Failure, failures.join("; ") unless failures.empty?
  end

  # What starts the child.
  attr_reader :command

  # [task] The Rake::Task to run in the child; once the child starts, it
  #   does nothing in this rake.
  # [log] The file that takes what the child prints.
  # [command] What starts the child: a rake that runs +task+, or the
  #   command that does its work, as one string for the shell or as words.
  # [env] Variables to set for the child.
  def initialize(task, log:, command: [Gem.ruby, "-S", "rake", task.name], env: {})
    @task = task
    @log = log
    @command = command
    @env = env
  end

  # Starts the child, and leaves the task nothing to do here.
  def start
    FileUtils.mkdir_p(File.dirname(@log))
    @pid = Process.spawn(@env, *@command, out: @log, err: %i[child out])
    @task.clear_actions.clear_prerequisites
    self
  end

  # Waits for the child, if it started, prints to +out+ what it printed,
  # and raises Failure unless it passed.
  def wait!(out: $stdout)
    return unless @pid

    _, status = Process.wait2(@pid)
    @pid = nil
    out.puts "#{name}, run beside the other checks, printed:", File.read(@log)
    raise Failure, "#{name} failed (#{status})" unless status.success?
  end

  # The task's name, with the child's variables if it has any.
  private def name
    [@task.name, *@env.map { |variable, value| "#{variable}=#{value}" }].join(" ")
  end
end
