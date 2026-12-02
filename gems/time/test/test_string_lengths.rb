# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A String of the longest length the Ruby can build, in the places time's
# Ruby layer copies, freezes, compares, or slices one a caller gave it.
#
# Ruby 4.0 on Windows, where a C long is 32 bits, builds no String past
# 2**31 - 1 bytes, and ends the process in String#b and String#byteslice of
# one that long, and in String#freeze raises ArgumentError for it. A Ruby
# with 64-bit lengths has no such limit, so each test passes the first
# length that does not fit a 32-bit signed length, 2**31, which it handles
# as any other. Each String is made and used in a child Ruby, since the
# fault ends the process (in_child ends one that outlives its limit).
#
# The tests run one at a time, each in one child, and a child holds at most
# two Strings of that length, 4 GiB where Strings are wide, as measured on
# Linux: the String a test gives an item and the copy the item keeps, or the
# String write_into slices and, where lengths are wide, the slice. The two
# that hold one are the comparison and the append. No test calls
# format_into with an item of that length, which holds four copies, 8 GiB,
# at once (the item's, the native description's, the native output's and
# the answer's).
class TestStringLengths < Minitest::Test
  include TimeSuite

  FD = T::FormatDescription

  # The length each test passes.
  private def longest
    wide_strings? ? 2 ** 31 : (2 ** 31) - 1
  end

  # Whether this Ruby's Strings are longer than a 32-bit long holds: asking
  # for a buffer of 2**31 bytes raises RangeError at once on a Ruby whose
  # lengths are 32 bits, before it allocates anything.
  private def wide_strings?
    String.new(capacity: 2 ** 31)
    true
  rescue RangeError
    false
  end

  # The script's prelude: the length, and a Literal and a StringLiteral of
  # each family, which Literal.new and StringLiteral.new copy from a String
  # that is gone when they return.
  private def script(body)
    <<~RUBY
      size = #{longest}
      fd = Ferro::Time::FormatDescription
      literal = ->(family, source) { fd.const_get(family).const_get(:LITERALS).fetch(:Literal).new(source) }
      text = ->(family, source) { fd.const_get(family)::StringLiteral.new(source) }
      #{body}
    RUBY
  end

  { "binary" => 255, "utf8" => 97 }.each do |kind, byte|
    define_method("test_a_literal_of_the_longest_#{kind}_string_is_held_frozen_and_binary") do
      source = (kind == "binary") ? '"\xFF".b * size' : '"a" * size'
      answer = in_child(script(<<~RUBY))
        source = #{source}
        field = literal.(:BorrowedFormatItem, source).deconstruct.first
        [
          field.bytesize, field.encoding.to_s, field.frozen?, field.equal?(source), field.getbyte(0), field.getbyte(size - 1),
          source.frozen?, source.bytesize,
        ]
      RUBY

      assert_equal [longest, Encoding::BINARY.to_s, true, false, byte, byte, false, longest], answer
    end
  end

  def test_a_string_literal_of_the_longest_string_is_held_frozen_and_utf8
    answer = in_child(script(<<~RUBY))
      source = String.new("a" * size, encoding: Encoding::BINARY)
      field = text.(:OwnedFormatItem, source).deconstruct.first
      [
        field.bytesize, field.encoding.to_s, field.frozen?, field.equal?(source), field.getbyte(size - 1),
        source.frozen?, source.encoding.to_s, source.bytesize,
      ]
    RUBY

    assert_equal [longest, "UTF-8", true, false, 97, false, Encoding::BINARY.to_s, longest], answer
  end

  # Comparing copies the Literal's bytes, so the Literal of the longest
  # String against a StringLiteral of one byte copies the longest String
  # as a comparison of two of them does, and holds one String of that
  # length, not three. The two that hold the same single byte answer true.
  %i[BorrowedFormatItem OwnedFormatItem].each do |family|
    define_method("test_a_#{family.to_s.downcase}_literal_of_the_longest_length_differs_from_a_string_literal_of_one_byte") do
      answer = in_child(script(<<~RUBY))
        bytes = literal.(:#{family}, "a" * size)
        GC.start
        string = text.(:#{family}, "a")
        [bytes == string, string == bytes, literal.(:#{family}, "a") == string, string == literal.(:#{family}, "a")]
      RUBY

      assert_equal [false, false, true, true], answer
    end
  end

  # The sink is not a String: write_into slices what time wrote by each
  # write call, and for one write of the longest String slices the whole of
  # it. It is called as format_into calls it, with what the native layer
  # answers, since format_into itself holds four copies of such a String
  # (the item's, the native description's, the native output's and the
  # answer's) where this holds one.
  def test_the_longest_string_time_wrote_is_written_to_a_sink_in_one_piece
    answer = in_child(script(<<~RUBY))
      sink = Object.new
      sink.instance_variable_set(:@sizes, [])
      def sink.write(piece) = @sizes << piece.bytesize
      count = Ferro::Time.const_get(:Arguments).write_into(sink, "a" * size, [size], size, nil)
      [count, sink.instance_variable_get(:@sizes)]
    RUBY

    assert_equal [longest, [longest]], answer
  end

  # The sink is a String: format_into appends to the caller's own, whatever
  # it holds, and the sum of its length and time's is the longest a String
  # holds when the String is one byte short of it and time writes one. The
  # String starts with a character of two bytes, and keeps its encoding.
  def test_a_byte_appended_to_a_string_one_byte_short_of_the_longest_makes_the_longest
    answer = in_child(script(<<~RUBY))
      output = ("a" * (size - 3)).prepend("\u00e9")
      GC.start
      count = Ferro::Time::Date::MIN.format_into(output, [literal.(:BorrowedFormatItem, "z")])
      [count, output.bytesize, output.encoding.to_s, output.getbyte(0), output.getbyte(size - 2), output.getbyte(size - 1)]
    RUBY

    assert_equal [1, longest, "UTF-8", 0xC3, 97, 122], answer
  end
end
