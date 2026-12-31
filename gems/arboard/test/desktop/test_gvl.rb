# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "lazy_owner"
require "open3"
require "rbconfig"

# Every call into arboard can block, so each releases Ruby's global VM lock
# (ext/ferro_arboard_dylib/src/gvl.rs).
# On every system a read can block on the program that owns the clipboard,
# and a write or a clear on the system's clipboard service; on Linux a write
# that waits serves the clipboard until another program takes it.
#
# These tests count the releases (ext/ferro_arboard_core/src/gvl.rs) rather than time a
# spinning thread. A released lock does not promise another thread runs:
# from Ruby 4.0.6 on, a thread back from a short blocking region takes the
# lock straight back when the thread it woke has not started yet
# (thread_pthread.c:846-867 and :1055-1066 at v4.0.9), and a spinner test
# failed that way in a few runs in ten. test_linux.rb shows a released lock
# at work: another thread replaces the text while a write waits. A read
# that waits seconds for its owner is long enough for another thread to
# run, so test_a_read_that_waits_for_the_owner_lets_other_threads_run looks
# for that thread's note from the middle of the read.
#
# The count comes from the private Clipboard#native_gvl_releases, a hook
# that exists only in the repository's build (the test-hooks feature,
# .agents/skills/bind-crate/SKILL.md, Test hooks). The packaged gem has
# no such method.
class TestGvl < Minitest::Test
  include ClipboardSuite

  # Every platform's reads can block, and so release the lock
  # (ext/ferro_arboard_dylib/src/gvl.rs).
  def test_reads_release_the_lock
    clipboard.set_text("read me")

    assert_equal 1, releases { clipboard.get_text }
  end

  # A read waits for the program that owns the clipboard to supply what it
  # promised (LazyOwner), so it releases the lock. The owner supplies its
  # text two seconds after it is asked, and a thread here notes the time
  # every hundredth of a second, which it can do in the middle of the read
  # only if the lock was released.
  if LazyOwner::SCRIPTS.key?(PLATFORM)
    def test_a_read_that_waits_for_the_owner_lets_other_threads_run
      clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      noted = [clock.call]
      noter = Thread.new { loop { noted << clock.call if clock.call - noted.last >= 0.01 } }
      Dir.mktmpdir("ferro-lazy-owner") do |dir|
        IO.popen(LazyOwner.command(PLATFORM, dir, delay: 2)) do |owner|
          assert_equal "ready\n", owner.gets, "the owner never set the clipboard"
          started = clock.call

          text = clipboard.get_text

          finished = clock.call
          Process.kill(:KILL, owner.pid)

          assert_equal "lazy", text
          assert_operator finished - started, :>=, 1.5, "the read did not wait for the owner"
          assert noted.any? { |time| time > started + 0.3 && time < finished - 0.2 },
            "no other thread ran while the read waited"
        end
      end
    ensure
      noter&.kill
    end
  end

  # A write or a clear waits too: on X11 for the X server's connection, on
  # Windows while arboard retries opening the clipboard (src/platform/
  # windows.rs:536-561), on macOS for the pasteboard server. So each
  # releases the lock, as every call into arboard but opening on macOS and
  # Windows does (ext/ferro_arboard_dylib/src/gvl.rs).
  def test_writes_and_clears_release_the_lock
    assert_equal 1, releases { clipboard.set_text("short") }
    assert_equal 1, releases { clipboard.set.html("<b>short</b>", nil) }
    assert_equal 1, releases { clipboard.clear }
    assert_equal 1, releases { clipboard.clear_with.default }
  end
end
