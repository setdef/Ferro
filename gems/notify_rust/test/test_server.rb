# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# NotifySuite::Server runs on Linux only, so the file runs there and nowhere else.
return unless NotifySuite::PLATFORM == :linux

# NotifySuite::Server's teardown removes the folder that holds its
# processes' sockets, so it must not do so while one of them is still exiting:
# dbus-daemon removes its socket as it exits, and a removal that lists the
# folder before the daemon unlinks the socket fails on it.
class TestServer < Minitest::Test
  include NotifySuite

  # How long a stand-in takes to exit after TERM, in seconds. Longer than
  # the polling the code under test does, shorter than a test's patience.
  SLOW_EXIT = 0.5

  def test_terminate_returns_only_after_a_process_that_is_not_its_child_has_exited
    Dir.mktmpdir("notify-rust-test") do |dir|
      pid = spawn_orphan(dir)

      Server.terminate(pid)

      refute Server.alive?(pid), "the process was still running"
    end
  end

  def test_terminate_returns_only_after_a_child_has_exited
    Dir.mktmpdir("notify-rust-test") do |dir|
      pid = spawn_slow_exiter(dir)
      wait_for_file(File.join(dir, "ready"))

      Server.terminate(pid)

      refute Server.alive?(pid), "the process was still running"
    end
  end

  def test_terminate_passes_over_a_process_that_has_already_gone
    pid = spawn(UNBUNDLED, RbConfig.ruby, "--disable-gems", "-e", "")
    Process.wait(pid)

    Server.terminate(pid)
  end

  private def slow_exiter(dir)
    <<~RUBY
      trap("TERM") { sleep #{SLOW_EXIT}; exit }
      File.write(#{File.join(dir, 'ready').dump}, "")
      sleep
    RUBY
  end

  private def spawn_slow_exiter(dir)
    spawn(UNBUNDLED, RbConfig.ruby, "--disable-gems", "-e", slow_exiter(dir))
  end

  private def write_slow_exiter(dir)
    path = File.join(dir, "exiter.rb")
    File.write(path, slow_exiter(dir))
    path
  end

  # Starts a process that init, not this one, parents, as dbus-daemon's
  # fork leaves it, and returns its pid once it is ready to be ended.
  private def spawn_orphan(dir)
    system(UNBUNDLED, "sh", "-c", '"$0" --disable-gems "$1" >/dev/null 2>&1 </dev/null & echo $! > "$2"',
      RbConfig.ruby, write_slow_exiter(dir), File.join(dir, "pid"), exception: true)
    wait_for_file(File.join(dir, "ready"))
    Integer(File.read(File.join(dir, "pid")))
  end

  # Waits for the stand-in to write +path+, as long as a child may run.
  private def wait_for_file(path)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + CHILD_LIMIT
    until File.exist?(path)
      flunk "#{path} did not appear within #{CHILD_LIMIT} s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.025
    end
  end
end
