# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# Ends a process at once, without letting it clean up, so that whatever
# waits for it sees that it failed: the test watchdog's guard ends a hanging
# test process this way (tasks/test_watchdog_guard.rb), and the rake or
# launcher that waits for that process must then fail.
#
# On Windows, Process.kill(:KILL, pid) does not: Ruby's kill() ends the
# process with TerminateProcess(handle, 0), and its waitpid() reports exit
# code 0 as a process that exited with status 0 (win32/win32.c, kill() and
# poll_child_status(), in Ruby 4.0.10 and in the 4.1 that
# tasks/windows_ruby.yml pins). taskkill /F ends it with exit code 1
# instead (setdef/Ferro#405).
module Termination
  # The command that ends the process +pid+, on Windows when +windows+. A
  # test process may run without RubyGems, and its guard with it, so the
  # default asks File rather than Gem.win_platform?.
  def self.command(pid, windows: !File::ALT_SEPARATOR.nil?)
    windows ? ["taskkill", "/F", "/PID", pid.to_s] : ["kill", "-KILL", pid.to_s]
  end

  # Ends the process +pid+ at once. Raises when the command that does it
  # cannot start or fails.
  def self.kill(pid)
    system(*command(pid), out: File::NULL, exception: true)
  end
end
