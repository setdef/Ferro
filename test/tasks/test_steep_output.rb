# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require_relative "../../tasks/steep_output"

# Tests the runner that fails a Steep step when Steep crashes while
# checking a file, using short Ruby scripts in place of Steep.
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

  # The case that got through: Steep logs the crash, skips the file, and
  # exits zero.
  def test_a_crash_fails_even_when_steep_exits_zero
    error = assert_raises(SteepOutput::Failure) { run_script("puts #{CRASH.dump}") }

    assert_includes error.message, "undefined method 'selector'"
    refute_includes error.message.lines.drop(1).join, "ruby.rb:120"
  end

  def test_a_crash_logged_on_stderr_fails
    assert_raises(SteepOutput::Failure) { run_script("warn #{CRASH.dump}") }
  end

  def test_a_type_error_fails_through_the_exit_status
    error = assert_raises(SteepOutput::Failure) { run_script(%(puts "1 error"; exit 1)) }

    assert_includes error.message, "failed"
  end

  def test_the_word_fatal_in_a_diagnostic_is_not_a_crash
    assert_empty SteepOutput.crashes("a.rb:3:5: [error] The method FATAL: [Steep is not defined\n")
  end
end
