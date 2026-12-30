# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"

# arboard's Clipboard is Send and Sync (src/lib.rs:510-516), so the extension
# is marked Ractor-safe and a frozen clipboard may be shared
# (docs/contributors/design/translation.md, "Sending to another Ractor").
# Without rb_ext_ractor_safe, every call from a non-main Ractor raises
# Ractor::UnsafeError.
#
# Each test is a script whose last value is what it checks. On Windows the
# script runs in a child process, because of a Ruby 4.0 bug there: a VM barrier
# (a GC inside a Ractor starts one) waits forever while the main Ractor has a
# thread asleep and its main thread waits in Ractor#value. Ruby's Windows
# barrier counts a Ractor as stopped only when all its threads are in blocking
# regions, which a sleeping thread is not (thread_win32.c:932-963,
# ractor.c:781-790, thread.c:170-178 and :1535 at v4.0.9), and Minitest and the
# test watchdog always keep threads asleep here. A child process has only its
# main thread. Elsewhere the script runs in this process.
# A sleeping thread, then Ractor.new { GC.start }.value, hangs that way on
# Windows with no gem loaded. POSIX counts running threads instead
# (thread_pthread.c:1439-1444), and Ruby's commit 90e729c9bc, first released
# in 4.1.0-preview1, replaced the Windows scheduler with the POSIX one
# (docs/contributors/design/translation.md, "Ruby 4.0's Ractor barrier on
# Windows").
class TestRactor < Minitest::Test
  include ClipboardSuite

  # The child: reads a script on stdin and writes its value as JSON.
  CHILD = <<~RUBY
    require "ferro/arboard"
    require "json"
    Warning[:experimental] = false
    $stdout.binmode.write(JSON.generate(eval($stdin.read, TOPLEVEL_BINDING)))
  RUBY

  # The value of +script+, run as the comment above says.
  private def run_script(script)
    return in_child(script) if PLATFORM == :windows

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    JSON.parse(JSON.generate(eval(script, TOPLEVEL_BINDING)))
  ensure
    Warning[:experimental] = experimental unless PLATFORM == :windows
  end

  private def in_child(script)
    Dir.mktmpdir("ferro-ractor") do |dir|
      child = File.join(dir, "child.rb")
      File.write(child, child_script(CHILD))
      output, errors, status = Open3.capture3(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), child,
        stdin_data: script, binmode: true)
      raise "the child Ruby failed: #{errors}" unless status.success?

      JSON.parse(output)
    end
  end

  def test_another_ractor_round_trips_text_through_a_shared_clipboard
    read, read_here = run_script(<<~RUBY)
      shared = Ractor.make_shareable(Ferro::Arboard::Clipboard.new)
      read = Ractor.new(shared) do |clipboard|
        clipboard.set_text("from a Ractor")
        clipboard.get_text
      end.value
      [read, Ferro::Arboard::Clipboard.new.get_text]
    RUBY

    assert_equal "from a Ractor", read
    assert_equal "from a Ractor", read_here
  end

  def test_another_ractor_opens_its_own_clipboard_and_rescues_arboards_errors
    raised = run_script(<<~RUBY)
      Ractor.new do
        clipboard = Ferro::Arboard::Clipboard.new
        clipboard.clear
        clipboard.get_text
      rescue Ferro::Arboard::Error::ContentNotAvailable => e
        e.message
      end.value
    RUBY

    assert_equal NOT_AVAILABLE, raised
  end

  # arboard's Clipboard is Send but not Clone (src/lib.rs:510-516), so no
  # Ractor can get a copy of an unfrozen one, and Ruby cannot move a typed data
  # object: the send is refused, with Ruby 4.0's TypeError (the class has no
  # allocator) or Ruby 4.1's Ractor::Error (the class has no Marshal hook to
  # copy it with). Only a frozen clipboard crosses, as shared
  # (docs/contributors/design/translation.md, "Sending to another Ractor").
  # The script runs in a lambda, so its locals stay out of the binding every
  # script shares, where another script's Ractor block would see them as
  # outer variables.
  def test_an_unfrozen_clipboard_is_refused_to_another_ractor
    refusal = run_script(<<~RUBY)
      -> do
        clipboard = Ferro::Arboard::Clipboard.new
        Ractor.new(clipboard) { |copy| copy }.value
        nil
      rescue TypeError, Ractor::Error => e
        [e.class.name, e.message]
      end.call
    RUBY

    refute_nil refusal, "the clipboard crossed to another Ractor"
    assert_includes refusal.last, "Ferro::Arboard::Clipboard"
  end

  # Get, Set, and Clear derive no Clone (arboard src/lib.rs:183, :222,
  # :268), so no copy exists to send, even over a frozen clipboard, which
  # another Ractor may share. Ruby 4.0 copies with clone, which raises the
  # TypeError of initialize_copy. Ruby 4.1 copies a plain object field by
  # field, so each builder holds a Native::NoClone, a typed data object with
  # no Marshal hook, which Ruby 4.1 refuses
  # (docs/contributors/design/translation.md, "Sending to another Ractor").
  def test_a_builder_is_refused_to_another_ractor_even_over_a_shared_clipboard
    refusals = run_script(<<~RUBY)
      -> do
        shared = Ractor.make_shareable(Ferro::Arboard::Clipboard.new)
        [shared.get, shared.set, shared.clear_with].map do |builder|
          Ractor.new(builder) { |copy| copy.class.name }.value
        rescue TypeError, Ractor::Error => e
          [e.class.name, e.message]
        end
      end.call
    RUBY

    assert_equal 3, refusals.size
    refusals.each do |refusal|
      assert_kind_of Array, refusal, "a builder crossed to another Ractor"
      if RUBY_VERSION >= "4.1"
        assert_equal "Ractor::Error", refusal.first
        assert_match(/\Acan not copy (a )?Ferro::Arboard::/, refusal.last)
      else
        assert_equal "TypeError", refusal.first
        assert_match(/\Acan't copy Ferro::Arboard::(Get|Set|Clear): arboard's (Get|Set|Clear) is not Clone\z/, refusal.last)
      end
    end
  end
end
