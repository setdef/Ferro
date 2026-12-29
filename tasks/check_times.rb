# frozen_string_literal: true

# How long each check of a CI job took, printed at the job's end, so that the
# figures for what a job holds can be read from a run's log
# (docs/contributors/design/gate.md, "Parts of the gate"). A log's
# timestamps don't give them: a check's output reaches the log when the
# check ends, and on Windows, whose Ruby doesn't write out what it printed
# before it starts a process, later still.
#
# === Example
#
#   CheckTimes.print do |times|
#     times.of("test:url") { Rake::Task["test:url"].invoke }
#   end
#   # Prints "took 88.9 s: test:url"
class CheckTimes
  # Yields a CheckTimes, and prints to +out+ what each of its checks took, in
  # the order they ran, once the block ends, a failed block too.
  #
  # [clock] Answers the time in seconds, counted from any moment.
  def self.print(out: $stdout, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    times = new(clock)
    yield times
  ensure
    times&.lines&.each { |line| out.puts line }
  end

  def initialize(clock)
    @clock = clock
    @took = []
  end

  # Runs the block and keeps how long it took under +name+, and returns the
  # block's value.
  def of(name)
    start = @clock.call
    yield
  ensure
    @took << [name, @clock.call - start]
  end

  # A line for each check.
  def lines
    @took.map { |name, seconds| format("took %<seconds>.1f s: %<name>s", seconds:, name:) }
  end
end
