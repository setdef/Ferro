# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../tasks/steep_output"

# Tests the runner that fails a Steep step when Steep logs an error, such
# as a crash while checking a file, using short Ruby scripts in place of
# Steep.
class TestSteepOutput < Minitest::Test
  # What Steep 2.1.0 printed, with the progress dots in front, when it
  # crashed on a file and went on to exit 0 (shortened to its first lines).
  CRASH = <<~OUTPUT
    # Type checking files:

    ..........2026-11-30 20:14:59.279: FATAL: [Steep 2.1.0] [typecheck:typecheck@0] [#type_check_file(gems/global_hotkey/lib/a.rb@global_hotkey)] Unexpected error: #<NoMethodError: undefined method 'selector' for an instance of Parser::Source::Map::Keyword>
    2026-11-30 20:14:59.280: ERROR: [Steep 2.1.0] [typecheck:typecheck@0]   /steep-2.1.0/lib/steep/diagnostic/ruby.rb:120:in 'Steep::Diagnostic::Ruby::InsufficientPositionalArguments#initialize'
    ..
    No type error detected. 🫖
  OUTPUT

  # What Steep 2.1.0 logged, and still printed "No type error detected" and
  # exited 0, for a method whose body it could not show to return `instance`
  # (shortened, without the stack of positions).
  UNCHECKED = <<~OUTPUT
    # Type checking files:

    ............2026-11-30 20:55:12.110: ERROR: [Steep 2.1.0] [typecheck:typecheck@0] [::Ferro::UsageLib::SpecChoice <: instance] `T <: instance` doesn't hold generally, but testing it with `::Ferro::UsageLib::SpecChoice <: instance && instance <: ::Ferro::UsageLib::SpecChoice` for compatibility
    No type error detected. 🫖
  OUTPUT

  private def run_script(source)
    out = StringIO.new
    output = SteepOutput.run!(RbConfig.ruby, "-e", source, out:)
    [output, out.string]
  end

  def test_clean_output_passes_and_is_echoed
    output, echoed = run_script(%(puts "# Type checking files:", "", "......", "No type error detected. 🫖"))

    assert_includes output, "No type error detected"
    assert_includes echoed, "No type error detected"
  end

  def test_the_command_gets_the_variables_it_is_given
    out = StringIO.new
    output = SteepOutput.run!(RbConfig.ruby, "-e", "puts ENV.fetch('FERRO_STEEP_GEM')", env: { "FERRO_STEEP_GEM" => "url" }, out:)

    assert_equal "url\n", output
  end

  # The case that got through: Steep logs the crash, skips the file, and
  # exits zero.
  def test_a_crash_fails_even_when_steep_exits_zero
    error = assert_raises(SteepOutput::Failure) { run_script("puts #{CRASH.dump}") }

    assert_includes error.message.lines.drop(1).join, "undefined method 'selector'"
    refute_includes error.message.lines.drop(1).join, "[typecheck:typecheck@0]"
  end

  # What Steep logs for a comparison it cannot decide: no crash, no type
  # error, and an exit status of zero.
  def test_an_error_level_line_fails_even_when_steep_exits_zero
    error = assert_raises(SteepOutput::Failure) { run_script("puts #{UNCHECKED.dump}") }

    assert_includes error.message.lines.drop(1).join, "`T <: instance` doesn't hold generally"
    refute_includes error.message.lines.drop(1).join, "2026-11-30"
  end

  def test_an_error_level_line_logged_on_stderr_fails
    assert_raises(SteepOutput::Failure) { run_script("warn #{UNCHECKED.dump}") }
  end

  def test_a_crash_logged_on_stderr_fails
    assert_raises(SteepOutput::Failure) { run_script("warn #{CRASH.dump}") }
  end

  def test_a_type_error_fails_through_the_exit_status
    error = assert_raises(SteepOutput::Failure) { run_script(%(puts "1 error"; exit 1)) }

    assert_includes error.message, "failed"
  end

  # One run waits for the file the other writes, and writes the one the
  # other waits for, so both pass only while they run at once.
  private def meeting(mine, other)
    <<~RUBY
      File.write(#{mine.dump}, "")
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
      sleep 0.05 until File.exist?(#{other.dump}) || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      exit 1 unless File.exist?(#{other.dump})
      puts "#{File.basename(mine)} met #{File.basename(other)}"
    RUBY
  end

  private def ruby_run(source)
    [[RbConfig.ruby, "--disable-gems", "-e", source], {}]
  end

  def test_several_runs_go_at_once_and_print_in_their_order_once_all_have_ended
    Dir.mktmpdir("steep") do |dir|
      first, second = %w[first second].map { |name| File.join(dir, name) }
      out = StringIO.new

      SteepOutput.run_all!([ruby_run(meeting(first, second)), ruby_run(meeting(second, first))], width: 2, out:)

      printed = out.string.lines.grep(/\A(?:first|second) met /)
      assert_equal ["first met second\n", "second met first\n"], printed
    end
  end

  # Each run holds a file while it lasts, and fails if another holds it.
  def test_no_more_runs_than_the_width_go_at_once
    Dir.mktmpdir("steep") do |dir|
      held = File.join(dir, "held")
      source = <<~RUBY
        File.open(#{held.dump}, File::CREAT | File::EXCL | File::WRONLY).close
        sleep 0.2
        File.delete(#{held.dump})
      RUBY

      SteepOutput.run_all!([ruby_run(source)] * 3, width: 1, out: StringIO.new)
    end
  end

  def test_every_failed_run_is_named_after_the_others_have_run
    out = StringIO.new
    runs = [ruby_run("puts 'one'; exit 1"), ruby_run("puts #{CRASH.dump}"), ruby_run("puts 'three'")]

    error = assert_raises(SteepOutput::Failure) { SteepOutput.run_all!(runs, width: 2, out:) }

    assert_includes error.message, "puts 'one'; exit 1"
    assert_includes error.message, "undefined method 'selector'"
    assert_includes out.string, "three\n"
  end

  # A run of one gem's Steep is the same whether its task or a push's
  # selection starts it, but for the workers a run beside others takes.
  def test_a_gem_s_run_checks_its_group_with_its_targets_alone
    assert_equal [%w[bundle exec steep check --group url], { "FERRO_STEEP_GEM" => "url" }], SteepOutput.gem_run("url")
    assert_equal [%w[bundle exec steep check --group url --jobs=2], { "FERRO_STEEP_GEM" => "url" }], SteepOutput.gem_run("url", jobs: 2)
  end

  def test_as_many_runs_go_at_once_as_the_processors_take_up_to_a_limit
    assert_equal 1, SteepOutput.at_once(1)
    assert_equal 3, SteepOutput.at_once(6)
    assert_equal SteepOutput::MOST, SteepOutput.at_once(32)
  end

  def test_the_word_fatal_or_error_in_a_diagnostic_is_not_a_logged_error
    assert_empty SteepOutput.errors("a.rb:3:5: [error] The method FATAL: [Steep is not defined\n")
    assert_empty SteepOutput.errors("a.rb:3:5: [error] The method ERROR: [Steep is not defined\n")
  end
end
