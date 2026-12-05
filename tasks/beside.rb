# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "fileutils"

# A rake task's work run in a child process, a rake or the command the
# task would run, beside the rake that starts it, which goes on with its
# other tasks meanwhile (docs/contributors/design/gate.md,
# "Checks that run beside the others"). What the child prints goes to a
# log, shown when the rake that started it waits for it, so the two runs'
# output does not interleave.
class Beside
  # Raised when the child fails.
  class Failure < StandardError; end

  # The line that begins what Beside.report prints, which the pre-push hook
  # looks for in a run's log.
  REPORT_HEADING = "Failed beside the other checks:"

  @failed = []

  class << self
    # The children that failed in this process, in the order they were
    # waited for.
    attr_reader :failed

    # Prints to +out+ what each failed child printed, less Ruby's warnings,
    # under REPORT_HEADING, or nothing if none failed. The run prints each
    # child's output when it waits, and the checks that run after a failed
    # one print more, so this puts the failure last, where a person or the
    # pre-push hook looking at the end of the run finds it.
    def report(out: $stdout)
      return if failed.empty?

      out.puts REPORT_HEADING
      failed.each do |child|
        out.puts "#{child.name}:", File.foreach(child.log).grep_v(/: warning: /)
      end
    end

    # Records a failed child, and has the process report it as it ends.
    def failed!(child)
      at_exit { report } if failed.empty?
      failed << child
    end
  end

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

  # The file that takes what the child prints.
  attr_reader :log

  # [task] The Rake::Task to run in the child; once the child starts, it
  #   does nothing in this rake. Or a name for work no task here holds.
  # [log] The file that takes what the child prints.
  # [command] What starts the child: a rake that runs +task+, or the
  #   command that does its work, as one string for the shell or as words.
  # [env] Variables to set for the child.
  # [chdir] The folder the child runs in, if not this rake's.
  def initialize(task, log:, command: [Gem.ruby, "-S", "rake", task.name], env: {}, chdir: nil)
    @task = task
    @log = log
    @command = command
    @env = env
    @chdir = chdir
  end

  # Starts the child, and leaves the task nothing to do here.
  def start
    FileUtils.mkdir_p(File.dirname(@log))
    @pid = Process.spawn(@env, *@command, out: @log, err: %i[child out], **{ chdir: @chdir }.compact)
    @task.clear_actions.clear_prerequisites if @task.is_a?(Rake::Task)
    self
  end

  # Waits for the child, if it started, prints to +out+ what it printed,
  # and raises Failure unless it passed.
  def wait!(out: $stdout)
    return unless @pid

    _, status = Process.wait2(@pid)
    @pid = nil
    out.puts "#{name}, run beside the other checks, printed:", File.read(@log)
    return if status.success?

    self.class.failed!(self)
    raise Failure, "#{name} failed (#{status})"
  end

  # The task's name, with the child's variables if it has any.
  def name
    [@task.is_a?(Rake::Task) ? @task.name : @task, *@env.map { |variable, value| "#{variable}=#{value}" }].join(" ")
  end
end
