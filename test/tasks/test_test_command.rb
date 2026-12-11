# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "minitest/test_task"
require "open3"
require "rbconfig"
require_relative "../../tasks/memory_tmpdir"
require_relative "../../tasks/test_command"

# Tests the argument list tasks/test.rake starts a gem's tests with. Minitest
# writes the command as one string for a POSIX shell, escaping a filter's
# | and * with a backslash, which cmd.exe on Windows does not read as an
# escape: it passes the backslash on, so a filter such as N=/a|b/ matched
# no test, and piped where it was not escaped. The list needs no shell.
class TestTestCommand < Minitest::Test
  # A test task whose filter and tests are as given, as rake's N and A
  # variables set them.
  private def task(filter)
    test_task = Minitest::TestTask.new(:throwaway)
    test_task.test_globs = []
    test_task.extra_args = ["-i", filter]
    test_task
  end

  def test_a_filter_with_shell_characters_reaches_the_tests_as_written
    filter = "/test_a|test_b.*|\"quoted\" it's$/"

    argv = TestCommand.argv(task(filter))

    assert_equal ["-i", filter], argv.last(2)
    assert_equal "--", argv[-3]
  end

  # The list starts the runner with the same program text Minitest wrote,
  # so what loads the tests is unchanged.
  def test_the_runner_is_the_program_text_minitest_wrote
    argv = TestCommand.argv(task("/x/"))
    runner = argv[argv.index("-e") + 1]

    assert_includes runner, "minitest/autorun"
  end

  def test_a_started_ruby_gets_the_filter_as_written
    filter = "/a|b*/"
    out, status = Open3.capture2(RbConfig.ruby, "-e", "print ARGV.last", "--", *TestCommand.argv(task(filter)))

    assert_predicate status, :success?
    assert_equal filter, out
  end

  # The tooling's tests start through the launcher that gives them a
  # temporary folder in memory (tasks/memory_tmpdir.rb), whichever way they
  # start, and it starts Ruby with the same arguments.
  def test_the_tooling_s_command_is_the_launcher_over_the_same_ruby_arguments
    expected = MemoryTmpdir.command([RbConfig.ruby, *TestCommand.argv(task("/x/"))])

    assert_equal expected, TestCommand.in_memory(task("/x/"), ruby: RbConfig.ruby)
  end

  # CI's RUBY variable names a Ruby by a path that RbConfig.ruby does not
  # have on Windows with Ruby 4.1, and the rake that starts the tests starts
  # them with the former.
  def test_the_given_ruby_starts_both_the_launcher_and_the_tests
    command = TestCommand.in_memory(task("/x/"), ruby: "named/ruby")

    assert_equal ["named/ruby", MemoryTmpdir::SCRIPT, "named/ruby"], command.first(3)
  end
end
