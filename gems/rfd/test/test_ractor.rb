# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rfd's builders are Send (src/file_dialog.rs:32-35,
# src/message_dialog.rs:24-26), so the extension is marked Ractor-safe and a
# shareable builder or FileHandle may cross Ractors
# (the SAFETY comment in ext/ferro_rfd/src/lib.rs). Without rb_ext_ractor_safe,
# every native call from a non-main Ractor raises Ractor::UnsafeError.
#
# On Windows the script runs in a child process, because of the Ruby 4.0
# barrier bug that docs/contributors/design/translation.md describes ("Ruby
# 4.0's Ractor barrier on Windows"): a GC inside a Ractor waits forever while
# the main Ractor has a sleeping thread, and Minitest and the watchdog keep
# some. Elsewhere it runs in this process.
class TestRactor < Minitest::Test
  include RfdSuite

  private def run_script(script)
    return in_child(script).first if PLATFORM == :windows

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    JSON.parse(JSON.generate(eval(script, TOPLEVEL_BINDING)))
  ensure
    Warning[:experimental] = experimental unless PLATFORM == :windows
  end

  def test_another_ractor_replays_a_shared_builder_through_rfd
    debug = run_script(<<~RUBY)
      dialog = Ractor.make_shareable(Ferro::Rfd::FileDialog.new.add_filter("text", ["txt"]).set_title("shared"))
      Ractor.new(dialog) { |shared| shared.debug }.value
    RUBY

    assert_includes debug, 'title: Some("shared")'
    assert_includes debug, 'Filter { name: "text", extensions: ["txt"] }'
  end

  def test_another_ractor_builds_its_own_dialogs_and_handles
    names = run_script(<<~RUBY)
      Ractor.new do
        [Ferro::Rfd::MessageDialog.new.set_level(Ferro::Rfd::MessageLevel::Warning).debug,
          Ferro::Rfd::FileHandle.from("/tmp/report.csv").file_name]
      end.value
    RUBY

    assert_includes names.first, "level: Warning"
    assert_equal "report.csv", names.last
  end

  # A builder holds only Ruby values, which Ruby copies itself, so an
  # unfrozen one reaches another Ractor as its own copy on every Ruby, and
  # changing the copy leaves the original alone. Each script runs in a
  # lambda, so its locals stay out of the binding every script shares.
  def test_an_unfrozen_builder_reaches_another_ractor_as_its_own_copy
    titles = run_script(<<~RUBY)
      -> do
        original = Ferro::Rfd::FileDialog.new.set_title("original")
        changed = Ractor.new(original) { |copy| copy.set_title("changed").debug[/title: Some\\("(\\w+)"\\)/, 1] }.value
        [changed, original.debug[/title: Some\\("(\\w+)"\\)/, 1]]
      end.call
    RUBY

    assert_equal %w[changed original], titles
  end

  # rfd's MessageDialog is Send and not Sync (src/message_dialog.rs:24-26),
  # and AsyncMessageDialog holds one, so Rust code moves one to another
  # thread and never shares one: by the Ractor row for such a type in
  # docs/contributors/design/translation.md, another Ractor is refused a
  # message dialog, frozen or not, and Ractor.make_shareable refuses one.
  # A file dialog, which rfd makes Sync, still crosses.
  def test_a_message_dialog_is_refused_to_another_ractor_frozen_or_not
    refusals = run_script(<<~RUBY)
      -> do
        refusal = lambda do |&block|
          block.call
          nil
        rescue TypeError, Ractor::Error => e
          e.class.name
        end
        [Ferro::Rfd::MessageDialog, Ferro::Rfd::AsyncMessageDialog].flat_map do |builder|
          [
            refusal.call { Ractor.new(builder.new.set_title("sent")) { |copy| copy.debug }.value },
            refusal.call { Ractor.new(builder.new.set_title("sent").freeze) { |copy| copy.debug }.value },
            refusal.call { Ractor.make_shareable(builder.new) },
          ]
        end + [refusal.call { Ractor.new(Ferro::Rfd::FileDialog.new.freeze) { |copy| copy.debug }.value }]
      end.call
    RUBY

    *message_dialogs, file_dialog = refusals
    message_dialogs.each { |refusal| refute_nil refusal, "a message dialog crossed to another Ractor" }
    assert_nil file_dialog
  end

  # rfd's futures are Send but not Clone (src/backend.rs:63-67), so no
  # Ractor can get a copy, and Ruby cannot move a typed data object: the
  # send is refused, with Ruby 4.0's TypeError from Future#initialize_copy
  # or Ruby 4.1's Ractor::Error, which has no hook to copy the native
  # future with (docs/contributors/design/translation.md, "Sending to
  # another Ractor").
  def test_an_unfrozen_future_is_refused_to_another_ractor
    refusal = run_script(<<~RUBY)
      -> do
        future = Ferro::Rfd::FileHandle.from("/tmp/report.csv").read
        Ractor.new(future) { |copy| copy }.value
        nil
      rescue TypeError, Ractor::Error => e
        [e.class.name, e.message]
      end.call
    RUBY

    refute_nil refusal, "the future crossed to another Ractor"
    assert_includes refusal.last, "Future"
  end

  # A frozen Future is shareable: another Ractor gets the object itself, and
  # waits on it as the main Ractor does (the Send-without-Clone row of
  # docs/contributors/design/translation.md). The native future answers the
  # same outcome to each Ractor, so the file is read once.
  def test_a_shareable_future_answers_in_another_ractor
    answers = run_script(<<~RUBY)
      require "tmpdir"
      -> do
        Dir.mktmpdir("ferro-rfd") do |dir|
          path = File.join(dir, "file")
          File.write(path, "shared")
          future = Ractor.make_shareable(Ferro::Rfd::FileHandle.from(path).read)
          [Ractor.new(future) { |shared| shared.value }.value, future.value]
        end
      end.call
    RUBY

    assert_equal %w[shared shared], answers
  end
end
