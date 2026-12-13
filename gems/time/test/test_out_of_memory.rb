# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A native copy of a caller's String that runs out of memory raises
# NoMemoryError, as Ruby's own copy does, where Rust's allocator would end
# the process (setdef/Ferro#450). Each case runs in a child that holds a
# String of SIZE bytes, then limits itself to the room the case names
# (MemoryLimit), so the copy fails and the child goes on.
class TestOutOfMemory < Minitest::Test
  include TimeSuite

  SIZE = 32 << 20

  CHILD = <<~RUBY
    require "ferro/time"
    require "tasks/memory_limit"
    size = Integer(ARGV.fetch(0))
    source = "\\0".b * size
    source.setbyte(size - 1, 1)
    native = Ferro::Time.const_get(:Native)
    fd = Ferro::Time::FormatDescription
    parsed = Ferro::Time::Parsing::Parsed
    room = size / 2
    work = case ARGV.fetch(1)
    when "literal"
      -> { fd::OwnedFormatItem.const_get(:LITERALS).fetch(:Literal).new(source) }
    when "slice"
      -> { native.slice_bytes(source, 0, size) }
    when "parse_literal"
      -> { parsed.parse_literal(source, "\\0".b) }
    when "parse_literal_rest"
      room = size * 3 / 2
      -> { parsed.parse_literal(source, "\\0".b) }
    when "parse_items"
      items = fd.parse_borrowed(1, "[year]")
      -> { parsed.new.parse_items(source, items) }
    when "parse_with_defaults"
      description = fd.parse_borrowed(1, "[year]")
      -> { Ferro::Time::Date.parse_with_defaults(source, description, parsed.new) }
    end
    MemoryLimit.hold(room)
    begin
      work.call
      puts "finished"
    rescue NoMemoryError => e
      puts "NoMemoryError: \#{e.message}"
    end
  RUBY

  %w[literal slice parse_literal parse_literal_rest parse_items parse_with_defaults].each do |operation|
    define_method("test_#{operation}_raises_no_memory_error_for_a_copy_it_cannot_make") do
      output, status = MemoryLimit.run(CHILD, SIZE, operation, load_path: [LIB])

      assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
      assert_equal "NoMemoryError: failed to allocate memory\n", output
    end
  end
end
