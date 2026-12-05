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
end
