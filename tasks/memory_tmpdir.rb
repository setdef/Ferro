# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "fileutils"
require "rbconfig"
require "tmpdir"

# Runs a command with a temporary folder in memory, so that the tooling's
# tests, which write files while the pre-push hook's compiles saturate the
# disk, do not wait for it (docs/contributors/design/gate.md, "Tests under
# the hook's load").
#
# It is a program of its own, <tt>ruby tasks/memory_tmpdir.rb COMMAND...</tt>,
# and not a step of the test run, because it deletes the folder after the
# command ends however it ends: the test watchdog ends a hanging test
# process without letting it clean up (tasks/test_watchdog.rb).
module MemoryTmpdir
  # The folder of memory a Linux system has.
  MEMORY = "/dev/shm"

  # This file, which runs a command when Ruby starts it.
  SCRIPT = __FILE__

  # The arguments that start +argv+, a command, through this program, which
  # +ruby+ starts.
  def self.command(argv, ruby: RbConfig.ruby)
    [ruby, SCRIPT, *argv]
  end

  # Runs +argv+ to its end with TMPDIR set to a new folder in +memory+,
  # which is deleted once the command ends, and answers the command's
  # Process::Status. Where +memory+ is not a writable folder, the command
  # runs with the temporary folder it would have had. +env+ and the other
  # keywords are Process.spawn's.
  def self.run(argv, memory: MEMORY, env: {}, **)
    folder = Dir.mktmpdir("ferro-tests", memory) if File.writable?(memory)
    pid = Process.spawn(env.merge(folder ? { "TMPDIR" => folder } : {}), *argv, **)
    Process.wait2(pid).last
  ensure
    FileUtils.rm_rf(folder) if folder
  end
end

if $PROGRAM_NAME == MemoryTmpdir::SCRIPT
  status = MemoryTmpdir.run(ARGV)
  exit(status.exitstatus || (128 + status.termsig))
end
