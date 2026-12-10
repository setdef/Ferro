# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "rbconfig"
require_relative "../../tasks/termination"

# Tests the kill that the test watchdog's guard ends a hanging test process
# with, after which whatever waits for the process sees that it failed
# (setdef/Ferro#405).
class TestTermination < Minitest::Test
  def test_a_killed_process_reports_that_it_failed
    pid = Process.spawn({ "RUBYOPT" => "--disable-gems" }, RbConfig.ruby, "-e", "sleep 30")
    Termination.kill(pid)
    _, status = Process.wait2(pid)

    refute_predicate status, :success?
  end

  def test_on_windows_taskkill_ends_the_process
    assert_equal %w[taskkill /F /PID 42], Termination.command(42, windows: true)
  end

  def test_elsewhere_kill_sends_the_process_sigkill
    assert_equal %w[kill -KILL 42], Termination.command(42, windows: false)
  end
end
