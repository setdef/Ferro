# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../tasks/gate_answers"

# What GateAnswers reads from the scripts of a fixture root, and when it runs
# them. Each script runs core Ruby alone.
class TestGateAnswers < Minitest::Test
  FIRST = GateAnswers::Questions.new(script: "first.rb")
  SECOND = GateAnswers::Questions.new(script: "second.rb", env: { "FERRO_SECOND" => nil })

  def setup
    @root = Dir.mktmpdir("ferro-gate-answers")
    @saved = File.join(@root, "saved.json")
    @before = ENV.to_h.slice(GateAnswers::VARIABLE, TestShard::VARIABLE, "FERRO_SECOND", "RUBYOPT")
    ENV[GateAnswers::VARIABLE] = nil
    ENV["RUBYOPT"] = "--disable-gems"
  end

  def teardown
    [GateAnswers::VARIABLE, TestShard::VARIABLE, "FERRO_SECOND", "RUBYOPT"].each { |name| ENV[name] = @before[name] }
    FileUtils.rm_rf(@root)
  end

  def test_it_runs_the_script_when_nothing_was_saved_and_reads_its_last_line
    root = root_answering("first", "asked")

    assert_equal "asked", GateAnswers.of(root, FIRST).fetch("answer")
  end

  # The script is rewritten after the save, so an answer that holds the old
  # word is the saved one, and no script ran to give it.
  def test_it_answers_what_was_saved_without_running_the_script_again
    root = root_answering("root", "saved")
    GateAnswers.save(root, @saved, questions: [FIRST])
    root_answering("root", "asked")

    assert_equal "saved", GateAnswers.of(root, FIRST).fetch("answer")
  end

  def test_it_saves_the_answers_to_each_set_of_questions_apart
    root = root_answering("root", "first")
    root_answering("root", "second", SECOND)
    GateAnswers.save(root, @saved, questions: [FIRST, SECOND])
    root_answering("root", "asked")
    root_answering("root", "asked", SECOND)

    assert_equal %w[first second], [FIRST, SECOND].map { |each| GateAnswers.of(root, each).fetch("answer") }
  end

  # The file holds other questions' answers alone.
  def test_it_runs_the_script_of_questions_that_were_not_saved
    root = root_answering("root", "first")
    GateAnswers.save(root, @saved, questions: [FIRST])
    root_answering("root", "second", SECOND)

    assert_equal "second", GateAnswers.of(root, SECOND).fetch("answer")
  end

  # What the process that asks has set, such as the desktop's variable, is
  # no part of the answers of a script whose questions unset it.
  def test_a_script_runs_without_what_its_questions_unset
    root = root(%(puts %({"root":"\#{Dir.pwd}","answer":"\#{ENV.fetch("FERRO_SECOND", "none")}"})), "root", SECOND)
    ENV["FERRO_SECOND"] = "set"

    assert_equal "none", GateAnswers.of(root, SECOND).fetch("answer")
  end

  # A child process inherits the variable, and may work in another checkout.
  def test_it_runs_the_script_of_a_root_other_than_the_one_saved
    GateAnswers.save(root_answering("one", "one"), @saved, questions: [FIRST])

    assert_equal "other", GateAnswers.of(root_answering("another", "other"), FIRST).fetch("answer")
  end

  # gate:since runs a part's shard of the tooling's tests with the variable
  # set, and what starts before those tests would record each task with it.
  def test_the_script_runs_without_a_test_shard
    root = root(%(puts %({"root":"\#{Dir.pwd}","answer":"\#{ENV.fetch("FERRO_TEST_SHARD", "none")}"})))
    ENV[TestShard::VARIABLE] = "0/2"

    assert_equal "none", GateAnswers.of(root, FIRST).fetch("answer")
  end

  def test_a_script_that_fails_says_where_and_what_it_printed
    root = root(%(abort "no such task"))

    error = assert_raises(RuntimeError) { GateAnswers.of(root, FIRST) }
    assert_includes error.message, root
    assert_includes error.message, "no such task"
  end

  def test_a_script_past_its_limit_is_ended
    root = root("sleep")

    error = assert_raises(RuntimeError) { GateAnswers.save(root, @saved, questions: [FIRST], limit: 1) }
    assert_includes error.message, "1 s"
    refute_path_exists @saved
  end

  # A root in +folder+ whose script for +questions+ prints a line, and then
  # its answers, with +answer+ among them.
  private def root_answering(folder, answer, questions = FIRST)
    root(%(puts "a task's line"\nputs %({"root":"\#{Dir.pwd}","answer":"#{answer}"})), folder, questions)
  end

  # A root in +folder+ whose script for +questions+ is +script+.
  private def root(script, folder = "root", questions = FIRST)
    root = File.join(@root, folder)
    FileUtils.mkdir_p(File.dirname(File.join(root, questions.script)))
    File.write(File.join(root, questions.script), script)
    root
  end
end
