# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# format answers the bytes of a deprecated Literal that are not UTF-8 as
# U+FFFD, as time's format does with String::from_utf8_lossy
# (src/formatting/formattable.rs:291-313). The native layer hands Ruby the
# bytes as they were written, and String#scrub! makes the replacements. Each
# input is one where the two could differ: a sequence cut short, an overlong
# form, a surrogate, a code point past U+10FFFF, and a byte no sequence
# holds. Each expected text is what from_utf8_lossy answers for the input,
# which one run of Rust's std over every sequence of one and two bytes,
# every three-byte sequence whose last byte is a boundary of the encoding,
# and every four-byte sequence of boundary bytes found equal to scrub
# (1,852,962 inputs).
class TestFormatLossy < Minitest::Test
  include TimeSuite

  REPLACEMENT = "\u{FFFD}"

  CASES = {
    "a sequence of two bytes cut short" => ["a\xC3", "a#{REPLACEMENT}"],
    "a sequence of three bytes cut after one" => ["\xE2", REPLACEMENT],
    "a sequence of three bytes cut after two" => ["\xE2\x82b", "#{REPLACEMENT}b"],
    "a sequence of four bytes cut after one" => ["\xF0", REPLACEMENT],
    "a sequence of four bytes cut after two" => ["\xF0\x9F", REPLACEMENT],
    "a sequence of four bytes cut after three" => ["\xF0\x9F\x98x", "#{REPLACEMENT}x"],
    "a euro sign, then a cut sequence" => ["€\xE2\x82", "€#{REPLACEMENT}"],
    "an overlong form of two bytes" => ["\xC0\x80", REPLACEMENT * 2],
    "an overlong form of three bytes" => ["\xE0\x80\x80", REPLACEMENT * 3],
    "an overlong form of four bytes" => ["\xF0\x80\x80\x80", REPLACEMENT * 4],
    "the lowest surrogate" => ["\xED\xA0\x80", REPLACEMENT * 3],
    "the highest surrogate" => ["\xED\xBF\xBF", REPLACEMENT * 3],
    "the code point past U+10FFFF" => ["\xF4\x90\x80\x80", REPLACEMENT * 4],
    "a lead byte no sequence starts with" => ["\xF5\x80\x80\x80", REPLACEMENT * 4],
    "a byte no sequence holds" => ["a\xFFb", "a#{REPLACEMENT}b"],
    "a continuation byte alone" => ["\x80\xBF", REPLACEMENT * 2],
    "valid text" => ["héllo \u{1F600}", "héllo \u{1F600}"],
  }.freeze

  CASES.each do |name, (bytes, expected)|
    define_method("test_format_answers_#{name.tr(' ,', '_')}_as_rust_does") do
      literal = quietly { T::FormatDescription::OwnedFormatItem.const_get(:LITERALS).fetch(:Literal).new(bytes.b) }
      text = quietly { T::Date::MIN.format(literal) }

      assert_equal expected, text
      assert_equal Encoding::UTF_8, text.encoding
    end
  end
end
