# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

using Ferro::Time::Error::Format::IoErrorConversion

# time's TryFrom<Format> for std::io::Error, on Ruby's IOError and
# SystemCallError under the refinement (gems/time/docs/contributors/design.md,
# "Refinements").
class TestIoErrorConversion < Minitest::Test
  E = Ferro::Time::Error

  def test_the_held_error_converts_back
    pipe = Errno::EPIPE.new
    assert_same pipe, SystemCallError.try_from(E::Format.from(pipe))
    assert_same pipe, Errno::EPIPE.try_from(E::Format.from(pipe))
    closed = IOError.new("closed stream")
    assert_same closed, IOError.try_from(E::Format::StdIo.new(closed))
  end

  def test_another_variant_is_a_different_variant
    assert_raises(E::DifferentVariant) { IOError.try_from(E::Format::InsufficientTypeInformation.new) }
    assert_raises(E::DifferentVariant) { SystemCallError.try_from(E::Format::InvalidComponent.new("year")) }
  end

  def test_the_other_ruby_class_is_refused
    error = assert_raises(TypeError) { IOError.try_from(E::Format.from(Errno::EPIPE.new)) }
    assert_equal "no implicit conversion of Errno::EPIPE into IOError", error.message
    assert_raises(TypeError) { SystemCallError.try_from(E::Format::StdIo.new("x")) }
    assert_raises(TypeError) { IOError.try_from(E::ComponentRange.new("hour", false)) }
  end
end
