# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "tmpdir"

# std's `Error` on notify-rust 4.19.0's `ImageError` (src/image.rs:139-146),
# which writes `source`: `CantOpen` answers the image crate's error, as the
# translation table's row for an error type of another crate gives it.
# `ImageError` is Linux's.
class TestImageError < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust

  DESCRIPTION = "description() is deprecated; use Display"

  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_description_is_stds_text_and_warns_as_deprecated
    skip_unless_platform(:linux)
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = true
    description = nil
    assert_output(nil, /warning: use the Display impl or to_string\(\)/) { description = NotifyRust::ImageError::TooBig.new.description }
    assert_equal DESCRIPTION, description
    Warning[:deprecated] = false
    assert_silent { NotifyRust::ImageError::CantOpen.new.description }
  ensure
    Warning[:deprecated] = deprecated
  end

  def test_the_variants_that_hold_nothing_have_no_source
    skip_unless_platform(:linux)
    [
      NotifyRust::ImageError::TooBig,
      NotifyRust::ImageError::WrongDataSize,
      NotifyRust::ImageError::CantConvert,
      NotifyRust::ImageError::CantOpen,
].each { |klass| assert_nil klass.new.source, klass }
  end

  def test_cause_is_rubys_own
    skip_unless_platform(:linux)
    assert_equal Exception, NotifyRust::ImageError.instance_method(:cause).owner
  end

  # The image crate wraps the io::Error of a missing file, and the io rule
  # gives its OS code's class.
  def test_cant_open_for_a_missing_file_answers_the_errno
    skip_unless_platform(:linux)
    error = assert_raises(NotifyRust::ImageError::CantOpen) { NotifyRust::Image.open("/no/such.png") }

    assert_instance_of Errno::ENOENT, error.source
  end

  # A file that does not decode is no io::Error: a RuntimeError with the
  # image crate's text.
  def test_cant_open_for_a_file_that_does_not_decode_answers_a_runtime_error
    skip_unless_platform(:linux)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.png")
      File.binwrite(path, "not a png")
      error = assert_raises(NotifyRust::ImageError::CantOpen) { NotifyRust::Image.open(path) }

      assert_instance_of RuntimeError, error.source
      refute_empty error.source.message
      assert_includes error.message, error.source.message
    end
  end

  # The array that holds the source is made after the strings it holds, and
  # each allocation can start a collection, which reads Ruby's stack but not
  # Rust's heap. A string held only in a Rust Vec is then freed, and its
  # slot given to the next object, so the message of the source reads as
  # something else, or the collector marks a freed slot. Collecting at every
  # allocation reaches both branches of the native layer's `held_source`:
  # an `io::Error` the image crate wraps (a missing file), and any other
  # error (a file that does not decode).
  #
  # Only the call that raises runs with the collector stressed, three times
  # for each branch: a collection at every allocation costs a full mark of
  # the heap each, so stressing the loop around it as well, two hundred
  # times, took four seconds alone and past the child's limit under the
  # hook's load (docs/contributors/design/gate.md, "Tests under the hook's
  # load"). The freed slot is read after the stress ends.
  def test_the_source_survives_a_collection_while_its_array_is_made
    skip_unless_platform(:linux)
    errors, = in_child(<<~RUBY)
      require "tmpdir"
      Dir.mktmpdir do |dir|
        path = File.join(dir, "bad.png")
        File.binwrite(path, "not a png")
        missing = File.join(dir, "missing.png")
        raise_stressed = lambda do |file|
          GC.stress = true
          Ferro::NotifyRust::Image.open(file)
        rescue Ferro::NotifyRust::ImageError::CantOpen => error
          error
        ensure
          GC.stress = false
        end
        seen = [path, missing].flat_map do |file|
          3.times.map do
            error = raise_stressed.call(file)
            [error.source.class.name, error.source.message, error.message]
          end
        end
        seen.uniq.map { |klass, text, message| [klass, text.sub(dir, "DIR"), message.include?(text)] }
      end
    RUBY
    assert_equal 2, errors.size, errors.inspect
    runtime, errno = errors.partition { |klass, _| klass == "RuntimeError" }.map(&:first)
    refute_empty runtime[1]
    assert runtime[2]
    assert_equal "Errno::ENOENT", errno[0]
  end
end
