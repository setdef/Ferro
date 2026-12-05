# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Slicing a URL that has an authority and an empty host ("x://", "foo://")
# at a password position. url 2.5.9 indexes its serialization one byte past
# the end there (src/slicing.rs:145 and :154, byte_at(username_end) with
# username_end == serialization.len(); src/lib.rs:2770-2772), so Rust panics.
# The gem refuses the slice first, as it refuses a backward one
# (docs/contributors/design/gems/url.md, "Inputs url panics on"), so Rust's
# panic hook prints nothing.
class TestSlicingEmptyAuthority < Minitest::Test
  include UrlSuite

  PASSWORD_POSITIONS = [Position::BeforePassword, Position::AfterPassword].freeze

  # Each way to write a range with a password position at one end.
  def ranges(position)
    {
      "#{position.debug}.." => position..,
      "...#{position.debug}" => ...position,
      "#{position.debug}...AfterPath" => position...Position::AfterPath,
      "BeforeScheme...#{position.debug}" => Position::BeforeScheme...position,
    }
  end

  %w[x:// foo:// wsa://].each do |input|
    PASSWORD_POSITIONS.each do |position|
      define_method("test_#{input.delete('^a-z')}_sliced_at_#{position.debug}_is_refused_as_ruby_refuses_a_backward_range") do
        url = Url.parse(input)
        ranges(position).each do |name, range|
          error = nil
          _out, err = capture_subprocess_io { error = assert_raises(RangeError, name) { url[range] } }
          assert_equal "index out of bounds: the len is #{input.size} but the index is #{input.size}", error.message, name
          assert_empty err, "Rust's panic hook wrote to stderr for #{name}"
        end
      end
    end
  end

  def test_the_other_positions_of_an_empty_authority_still_slice
    url = Url.parse("x://")

    assert_equal "", url[Position::BeforeUsername..]
    assert_equal "", url[Position::BeforeHost..]
    assert_equal "x://", url[...Position::AfterHost]
  end

  def test_an_authority_with_a_host_slices_at_the_password_positions
    url = Url.parse("x://h")

    assert_equal "h", url[Position::AfterPassword..]
    assert_equal "x://", url[...Position::BeforePassword]
  end
end
