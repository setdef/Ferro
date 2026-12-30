# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "rbconfig"

# SetExtLinux#wait exists on Linux only, so the file runs there and nowhere
# else.
return unless ClipboardSuite::PLATFORM == :linux

# A write that waits (SetExtLinux#wait) serves the clipboard until another
# program takes it, and arboard has no call that ends the wait. The gem runs
# it on a thread of its own, so an interrupt and the process's exit end the
# Ruby call, as a Rust program whose main returns ends its waiting threads
# (gems/arboard/docs/contributors/design.md, "A write that waits").
#
# Each test runs a child Ruby, so a child that cannot exit fails the test
# rather than hanging the suite: the test waits for it a bounded time, then
# kills it. Nothing else takes the clipboard while a child waits, so only
# the process's own exit, or the interrupt, can end it.
class TestWaitingWrite < Minitest::Test
  include ClipboardSuite

  # How long a child has to exit once it is ready. Exiting takes a fraction
  # of a second; only a child that waits for the write reaches it.
  EXIT_LIMIT = 10

  # A child's first lines: it opens a Clipboard, starts a write that waits
  # on another thread, and prints "ready" once a second Clipboard reads the
  # text back, so the write has set it and waits.
  HOLD = <<~RUBY
    require "ferro/arboard"
    $stdout.sync = true
    clipboard = Ferro::Arboard::Clipboard.new
    probe = Ferro::Arboard::Clipboard.new
    waiting = Thread.new { clipboard.set.wait.text("held") }
    Thread.pass until (probe.get_text rescue nil) == "held"
    puts "ready"
  RUBY

  # Runs +script+ in a child Ruby, waits up to 30 seconds for it to print
  # "ready", then up to EXIT_LIMIT seconds for it to exit, killing it after.
  # Returns the lines it printed after "ready", and its status, nil when it
  # had to be killed.
  private def run_child(script)
    lib = File.expand_path("../../lib", __dir__)
    output, writer = IO.pipe
    pid = spawn(RbConfig.ruby, "-I", lib, "-e", child_script(script), in: File::NULL, out: writer)
    writer.close
    exited = Process.detach(pid)
    assert output.wait_readable(30), "the child never got ready"
    assert_equal "ready\n", output.gets
    status = exited.join(EXIT_LIMIT)&.value
    # The child holds the pipe open until it ends, so it ends first.
    unless status
      Process.kill(:KILL, pid)
      exited.join
    end
    [output.read.lines(chomp: true), status]
  ensure
    if exited&.alive?
      Process.kill(:KILL, pid)
      exited.join
    end
    output&.close
  end

  def test_the_process_exits_when_its_main_thread_ends_while_another_thread_waits
    lines, status = run_child(HOLD)

    assert status, "the process waited for the write before it exited"
    assert_predicate status, :success?
    assert_empty lines
  end

  def test_thread_kill_ends_a_waiting_write
    lines, status = run_child(<<~RUBY)
      #{HOLD}
      waiting.kill
      puts waiting.join(#{EXIT_LIMIT}) ? "ended" : "waiting"
    RUBY

    assert_equal ["ended"], lines
    assert status, "the process waited for the write before it exited"
    assert_predicate status, :success?
  end

  # Timeout raises in the waiting thread (Thread#raise). The write's thread
  # goes on serving the text, and keeps the Clipboard's turn, so a read on
  # the same Clipboard waits for it; the process's exit ends both.
  def test_timeout_ends_a_waiting_write_and_the_write_goes_on_serving
    lines, status = run_child(<<~RUBY)
      require "timeout"
      require "ferro/arboard"
      $stdout.sync = true
      clipboard = Ferro::Arboard::Clipboard.new
      probe = Ferro::Arboard::Clipboard.new
      ended = begin
        Timeout.timeout(1) { clipboard.set.wait.text("held") }
        "returned"
      rescue Timeout::Error
        "timed out"
      end
      puts "ready"
      puts ended
      puts probe.get_text
      reader = Thread.new { clipboard.get_text }
      puts reader.join(0.5) ? "read" : "waiting for the turn"
    RUBY

    assert_equal ["timed out", "held", "waiting for the turn"], lines
    assert status, "the process waited for the write before it exited"
    assert_predicate status, :success?
  end

  def test_exit_bang_ends_a_process_whose_thread_waits
    lines, status = run_child(<<~RUBY)
      #{HOLD}
      exit!(0)
    RUBY

    assert status, "the process waited for the write before it exited"
    assert_predicate status, :success?
    assert_empty lines
  end

  # The wait ends when another program takes the clipboard, here this one,
  # five seconds after the child starts serving. The call then returns, and
  # the Clipboard's turn is free again: a write and a read on it go through.
  def test_a_write_that_waits_returns_once_another_program_takes_the_clipboard
    lib = File.expand_path("../../lib", __dir__)
    script = <<~RUBY
      require "ferro/arboard"
      $stdout.sync = true
      clipboard = Ferro::Arboard::Clipboard.new
      clipboard.set.wait.text("held")
      puts "returned"
      clipboard.set_text("after")
      puts clipboard.get_text
    RUBY
    output, writer = IO.pipe
    pid = spawn(RbConfig.ruby, "-I", lib, "-e", child_script(script), in: File::NULL, out: writer)
    writer.close
    exited = Process.detach(pid)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
    until (clipboard.get_text rescue nil) == "held" # rubocop:disable Style/RescueModifier
      flunk "the child never served its text" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      Thread.pass
    end
    sleep 5

    assert_predicate exited, :alive?, "the write returned before anything took the clipboard"
    clipboard.set_text("taken")
    status = exited.join(EXIT_LIMIT)&.value

    assert status, "the write still waits after this process took the clipboard"
    assert_predicate status, :success?
    assert_equal %w[returned after], output.read.lines(chomp: true)
  ensure
    if exited&.alive?
      Process.kill(:KILL, pid)
      exited.join
    end
    output&.close
  end
end
