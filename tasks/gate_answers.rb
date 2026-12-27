# frozen_string_literal: true

require "json"
require "rbconfig"
require "timeout"
require "tmpdir"
require_relative "test_shard"

# What the Rakefile answers to the questions TestGateAffected asks it, which
# a script asks in a process of its own (test/tasks/gate_questions.rb).
#
# Loading the Rakefile there and answering takes seconds, more than a test's
# limit on a busy machine, so rake runs the script before the tooling's
# tests start (#save), where the time is no test's, and the tests read what
# rake saved (#of).
#
# === Example
#
#   GateAnswers.save(root, File.join(root, "tmp/gate-answers.json"))
#   GateAnswers.of(root).fetch("default")
module GateAnswers
  # The script, relative to the root it runs in.
  SCRIPT = "test/tasks/gate_questions.rb"

  # Seconds the script may take before it counts as hung: five times the
  # test watchdog's limit, which it passed beside the pre-push hook's load.
  LIMIT = 300

  # The environment variable that holds the file of the last #save, which the
  # test processes rake starts inherit.
  VARIABLE = "FERRO_GATE_ANSWERS"

  # Writes the answers about the checkout in +root+ into +file+.
  def self.save(root, file, limit: LIMIT)
    answers = ask(root, limit)
    FileUtils.mkdir_p(File.dirname(file))
    File.binwrite(file, JSON.generate(answers))
    ENV[VARIABLE] = File.expand_path(file)
  end

  # The answers about the checkout in +root+: what #save wrote for it, or
  # else the script's answers now.
  def self.of(root)
    saved(root) || ask(root, LIMIT)
  end

  def self.saved(root)
    file = ENV.fetch(VARIABLE, nil) or return
    return unless File.file?(file)

    answers = JSON.parse(File.read(file, encoding: Encoding::UTF_8))
    answers if File.identical?(answers.fetch("root"), root)
  end
  private_class_method :saved

  def self.ask(root, limit)
    Dir.mktmpdir("ferro-gate-questions") do |folder|
      output, errors = %w[output errors].map { |name| File.join(folder, name) }
      # Without the shard CI's parts run the tooling's tests with, which the
      # script would record beside each task's name.
      pid = Process.spawn({ TestShard::VARIABLE => nil }, RbConfig.ruby, SCRIPT,
        chdir: root, in: File::NULL, out: output, err: errors)
      unless wait(pid, limit).success?
        raise "#{SCRIPT} failed in #{root}: #{File.read(errors, encoding: Encoding::UTF_8)}"
      end

      JSON.parse(File.readlines(output, encoding: Encoding::UTF_8).last)
    end
  end
  private_class_method :ask

  def self.wait(pid, limit)
    Timeout.timeout(limit) { Process.wait2(pid).last }
  rescue Timeout::Error
    Process.kill(:KILL, pid)
    Process.wait(pid)
    raise "#{SCRIPT} did not finish within #{limit} s"
  end
  private_class_method :wait
end
