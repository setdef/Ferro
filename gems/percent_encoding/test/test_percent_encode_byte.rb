# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: MIT OR Apache-2.0
# SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
# SPDX-SnippetComment: percent_encode_byte's test and example ported from
#   percent-encoding 2.3.2 src/lib.rs:60-71, :372-378
#++

# percent-encoding's percent_encode_byte, with the crate's own test and
# example.
class TestPercentEncodeByte < Minitest::Test
  def test_percent_encode_byte
    (0..0xFF).each do |byte|
      assert_equal format("%%%02X", byte), Ferro::PercentEncoding.percent_encode_byte(byte)
    end
  end

  def test_the_example
    assert_equal "%66%6F%6F%20%62%61%72", "foo bar".bytes.map { |byte| Ferro::PercentEncoding.percent_encode_byte(byte) }.join
  end

  def test_a_byte_converts_as_an_integer_argument_of_ruby_s_does
    answers_to_int = Object.new
    def answers_to_int.to_int = 65

    [65.9, Rational(131, 2), answers_to_int].each do |byte|
      assert_equal "%41", Ferro::PercentEncoding.percent_encode_byte(byte)
      assert_equal Ferro::PercentEncoding::AsciiSet::EMPTY.add(65), Ferro::PercentEncoding::AsciiSet::EMPTY.add(byte)
    end
    assert_raises(FloatDomainError) { Ferro::PercentEncoding.percent_encode_byte(Float::NAN) }
  end

  def test_a_value_no_u8_holds_is_a_range_error
    assert_raises(RangeError) { Ferro::PercentEncoding.percent_encode_byte(0x100) }
    assert_raises(TypeError) { Ferro::PercentEncoding.percent_encode_byte("a") }
  end
end

#--
# SPDX-SnippetEnd
#++
