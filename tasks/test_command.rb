# frozen_string_literal: true

require "shellwords"

# The arguments a test process starts with, a gem's or the repository's
# (tasks/test.rake).
#
# Minitest::TestTask#make_test_cmd writes the command as one string for a
# POSIX shell: the runner in single quotes and each extra argument
# escaped with a backslash. Rake's +sh+ gives a string to cmd.exe on
# Windows, which reads neither, so a filter such as <tt>N=/a|b/</tt> arrived
# as <tt>/a\|b/</tt> and matched no test. Read back with the rules that
# wrote it, the string is the list of arguments it stood for, which needs
# no shell on any system.
module TestCommand
  # The arguments +test_task+ would start Ruby with, as a list.
  def self.argv(test_task)
    Shellwords.split(test_task.make_test_cmd)
  end
end
