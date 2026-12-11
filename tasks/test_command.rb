# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "shellwords"
require_relative "memory_tmpdir"

# The arguments a test process starts with, a gem's or the tooling's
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

  # The command that starts +test_task+'s tests through MemoryTmpdir, as a
  # list, with +ruby+ starting both the launcher and the tests. The tooling's
  # tests start this way, whether rake runs them or the pre-push hook starts
  # them in shards beside its other checks. The caller passes the Ruby that
  # Rake's FileUtils::RUBY names, which CI sets with the RUBY variable and
  # which differs from RbConfig.ruby there on Windows with Ruby 4.1.
  def self.in_memory(test_task, ruby:)
    MemoryTmpdir.command([ruby, *argv(test_task)], ruby:)
  end
end
