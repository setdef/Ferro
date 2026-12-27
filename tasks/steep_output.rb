# frozen_string_literal: true

require "etc"
require "open3"
require "stringio"

# Runs Steep and fails when it logs an error, as when it crashes while
# checking a file.
#
# Steep reports a crash inside its code as a log line at the
# <tt>FATAL</tt> level, skips that file, and carries on to print "No type
# error detected" and exit zero, so the gate passed with the file unchecked
# (Steep 2.1.0 did so on <tt>super() { ... }</tt> in a subclass whose
# +initialize+ takes an argument). It logs a comparison it cannot decide, and
# the lines of a crash's backtrace, at the <tt>ERROR</tt> level, with the
# same exit. This runner reads the output instead of trusting the exit
# status.
class SteepOutput
  # The line Steep's logger writes at its +FATAL+ or +ERROR+ level: a
  # timestamp, the level, and the Steep version in brackets, which a type
  # error's diagnostic never starts with. The progress dots Steep prints
  # before it can come first on the line.
  LOGGED = /\A[.FE]*\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+: (?:FATAL|ERROR): \[Steep /

  # The workers of a run beside others: the count Steep itself takes on CI,
  # where CI=true (Steep 2.1.0, Steep::CLI#setup_jobs_for_ci), so that a
  # machine with no CI variable does not start a worker for each processor
  # in every run at once.
  JOBS = 2

  # The most runs that go at once. Each holds the signatures of its gem and
  # the gems that gem needs in each of its processes.
  MOST = 4

  # How many runs go at once on a machine with +processors+ processors: one
  # for each run's workers, up to MOST.
  def self.at_once(processors = Etc.nprocessors)
    (processors / JOBS).clamp(1, MOST)
  end

  # Raised when Steep fails or logs an error; the message lists the lines.
  class Failure < StandardError; end

  # The +FATAL+ and +ERROR+ lines in +output+, each cut before its position
  # path, which repeats the whole stack of nodes Steep was in.
  def self.errors(output)
    output.lines.grep(LOGGED).map { |line| line.chomp.sub(/\A[^\]]*\]( \[[^\]]*\])*/, "").strip }
  end

  # The command and variables, as #run! and #run_all! take them, of the run
  # that checks the gem named +name+ alone (Steepfile), with +jobs+ workers,
  # or as many as Steep chooses.
  def self.gem_run(name, jobs: nil)
    [["bundle", "exec", "steep", "check", "--group", name, *("--jobs=#{jobs}" if jobs)], { "FERRO_STEEP_GEM" => name }]
  end

  # Runs +command+ with +env+'s variables, a +nil+ one unset, echoing its
  # output to +out+, and raises Failure if it exits non-zero or logs an
  # error. Returns the output.
  def self.run!(*command, env: {}, out: $stdout)
    out.puts command.join(" ")
    output, status = Open3.capture2e(env, *command)
    out.print output
    raise Failure, "#{command.join(' ')} failed" unless status.success?

    found = errors(output)
    raise Failure, "#{command.join(' ')} logged an error:\n#{found.map { |line| "  #{line}" }.join("\n")}" if found.any?

    output
  end

  # Runs each of +runs+, a command and the variables #run! takes, at most
  # +width+ at once. Prints to +out+ what each printed, in their order, once
  # all have ended, so that two runs' output never mixes, and then raises
  # Failure with what each failed run's Failure said.
  def self.run_all!(runs, width:, out: $stdout)
    waiting = Queue.new
    runs.each_with_index { |run, place| waiting << [run, place] }
    waiting.close
    printed = runs.map { StringIO.new }
    failed = []
    Array.new([width, runs.size].min) do
      Thread.new do
        while (taken = waiting.pop)
          (command, env), place = taken
          begin
            run!(*command, env:, out: printed[place])
          rescue Failure => e
            failed[place] = e.message
          end
        end
      end
    end.each(&:join)
    printed.each { |each| out.print each.string }
    raise Failure, failed.compact.join("\n") if failed.any?
  end
end
