# frozen_string_literal: true

require "json"
require "rbconfig"
require "timeout"
require "tmpdir"
require_relative "test_shard"

# What the Rakefile answers to the questions that tooling tests ask it, each
# set of which a script asks in a process of its own.
#
# Loading the Rakefile there and answering takes seconds, more than a test's
# limit on a busy machine, so rake runs each script before the tooling's
# tests start (#save), where the time is no test's, and the tests read what
# rake saved (#of).
#
# === Example
#
#   GateAnswers.save(root, File.join(root, "tmp/gate-answers.json"))
#   GateAnswers.of(root, GateAnswers::GATE).fetch("default")
module GateAnswers
  # A set of questions: the +script+ that asks them, relative to the root it
  # runs in, and prints its answers, its root among them, as JSON on its last
  # line; and the environment it runs with, where +nil+ unsets a variable.
  class Questions < Data.define(:script, :env)
    def initialize(script:, env: {})
      super
    end
  end

  # What TestGateAffected asks.
  GATE = Questions.new(script: "test/tasks/gate_questions.rb")

  # What TestDesktopTasks asks, without what the process that asks may have
  # set of the desktop tests and the slow ones.
  DESKTOP = Questions.new(script: "test/tasks/desktop_questions.rb",
    env: { "FERRO_DESKTOP" => nil, "FERRO_FAST_TIER" => nil })

  # The questions whose answers rake saves before the tooling's tests start.
  ALL = [GATE, DESKTOP].freeze

  # Seconds a script may take before it counts as hung: five times the
  # test watchdog's limit, which one passed beside the pre-push hook's load.
  LIMIT = 300

  # The environment variable that holds the file of the last #save, which the
  # test processes rake starts inherit.
  VARIABLE = "FERRO_GATE_ANSWERS"

  # Writes the answers to each of +questions+ about the checkout in +root+
  # into +file+.
  def self.save(root, file, questions: ALL, limit: LIMIT)
    answers = questions.to_h { |each| [each.script, ask(root, each, limit)] }
    FileUtils.mkdir_p(File.dirname(file))
    File.binwrite(file, JSON.generate(answers))
    ENV[VARIABLE] = File.expand_path(file)
  end

  # The answers to +questions+ about the checkout in +root+: what #save wrote
  # for it, or else their script's answers now.
  def self.of(root, questions)
    saved(root, questions) || ask(root, questions, LIMIT)
  end

  def self.saved(root, questions)
    file = ENV.fetch(VARIABLE, nil) or return
    return unless File.file?(file)

    answers = JSON.parse(File.read(file, encoding: Encoding::UTF_8))[questions.script]
    answers if answers && File.identical?(answers.fetch("root"), root)
  end
  private_class_method :saved

  def self.ask(root, questions, limit)
    script = questions.script
    Dir.mktmpdir("ferro-gate-questions") do |folder|
      output, errors = %w[output errors].map { |name| File.join(folder, name) }
      # Without the shard CI's parts run the tooling's tests with, which the
      # gate's script would record beside each task's name.
      pid = Process.spawn({ TestShard::VARIABLE => nil, **questions.env }, RbConfig.ruby, script,
        chdir: root, in: File::NULL, out: output, err: errors)
      unless wait(pid, script, limit).success?
        raise "#{script} failed in #{root}: #{File.read(errors, encoding: Encoding::UTF_8)}"
      end

      JSON.parse(File.readlines(output, encoding: Encoding::UTF_8).last)
    end
  end
  private_class_method :ask

  def self.wait(pid, script, limit)
    Timeout.timeout(limit) { Process.wait2(pid).last }
  rescue Timeout::Error
    Process.kill(:KILL, pid)
    Process.wait(pid)
    raise "#{script} did not finish within #{limit} s"
  end
  private_class_method :wait
end
