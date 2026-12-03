# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "rbconfig"
require "tmpdir"

# On macOS and Windows, arboard 3.7.0 crashes the process when two threads
# each call it through a Clipboard of their own: the same calls from two
# Rust threads end in a segmentation fault, or an abort, though arboard
# asserts its Clipboard is Sync. The gem takes one lock across all
# Clipboards there, so a second caller waits its turn
# (doc/contributors/design/gems/arboard.md, "The system's lock").
#
# Each test runs its threads or Ractors in a child process, so a crash
# fails the test and leaves the suite running.
class TestSystemLock < Minitest::Test
  include ClipboardSuite

  # The calls each worker makes on a Clipboard of its own, as the crash
  # needs them: a write and a read, over and over.
  WORK = <<~'RUBY'
    def work(count)
      clipboard = Ferro::Arboard::Clipboard.new
      count.times do |i|
        clipboard.set_text("worker #{i}")
        clipboard.get_text
      rescue Ferro::Arboard::Error::ContentNotAvailable
        nil
      end
      :finished
    end
  RUBY

  # Seconds a child gets, well within the 60 the test watchdog allows a
  # test (tasks/test_watchdog.rb), so that a child that hangs is ended and
  # described by BoundedChild, not left to the watchdog, which sees none of
  # a child's threads. A child that finishes takes about a second.
  CHILD_LIMIT = 30

  # The exit status and the output of a child Ruby that runs +script+. It
  # runs from a file, since Ruby on Windows expands an <tt>-e</tt> argument as a
  # shell would (Ruby v4.0.10 <tt>win32/win32.c:1685-1859</tt>).
  private def in_child(script)
    Dir.mktmpdir("ferro-system-lock") do |dir|
      path = File.join(dir, "child.rb")
      File.write(path, <<~RUBY)
        require "ferro/arboard"
        Warning[:experimental] = false
        #{WORK}
        #{script}
      RUBY
      BoundedChild.run(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), path, limit: CHILD_LIMIT)
    end
  end

  private def assert_finished(status, output)
    refute_nil status, output
    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    assert_equal "finished\n", output
  end

  def test_threads_that_each_hold_a_clipboard_may_call_at_once
    assert_finished(*in_child(<<~RUBY))
      threads = Array.new(4) { Thread.new { work(100) } }
      puts threads.map(&:value).uniq.map(&:to_s).join
    RUBY
  end

  # Quarantined on Linux with Ruby 4.0: in CI run 47029434002 (the Wayland
  # pass, Ruby 4.0.10 on a two-core runner) the child never finished, yet
  # about 500 runs of this test on Linux with Ruby 4.0.10, at that commit
  # and at the last one whose run passed, all finished. No commit between
  # them changed what the child reaches, and the log holds nothing of the
  # child's own threads. On Linux each Clipboard has a gate of its own, so
  # this test guards little there: the shared lock it covers is the one
  # macOS and Windows take.
  def test_ractors_that_each_hold_a_clipboard_may_call_at_once
    if PLATFORM == :linux && RUBY_VERSION < "4.1"
      skip "hung once on Linux with Ruby 4.0 (CI run 47029434002), cause unknown"
    end

    assert_finished(*in_child(<<~RUBY))
      ractors = Array.new(4) { Ractor.new { work(100) } }
      puts ractors.map(&:value).uniq.map(&:to_s).join
    RUBY
  end
end
