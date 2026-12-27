# frozen_string_literal: true

require "test_helper"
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

  def test_the_word_fatal_or_error_in_a_diagnostic_is_not_a_logged_error
    assert_empty SteepOutput.errors("a.rb:3:5: [error] The method FATAL: [Steep is not defined\n")
    assert_empty SteepOutput.errors("a.rb:3:5: [error] The method ERROR: [Steep is not defined\n")
  end
end
