# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A native copy of a caller's String that runs out of memory raises
# NoMemoryError, as Ruby's own copy does, where Rust's allocator would end
# the process (setdef/Ferro#450). Each case runs in a child that holds a
# String of SIZE bytes, then limits itself to half as much again
# (MemoryLimit), so the copy fails and the child goes on. desktop/
# test_out_of_memory.rb has the cases that reach a clipboard.
class TestOutOfMemory < Minitest::Test
  include ClipboardSuite

  SIZE = 32 << 20

  CHILD = <<~RUBY
    require "ferro/arboard"
    require "tasks/memory_limit"
    size = Integer(ARGV.fetch(0))
    source = "\\0".b * size
    source.setbyte(size - 1, 1)
    work = case ARGV.fetch(1)
    when "new"
      -> { Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: source) }
    when "debug"
      image = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: source.freeze)
      -> { image.debug }
    end
    MemoryLimit.hold(size / 2)
    begin
      work.call
      puts "finished"
    rescue NoMemoryError => e
      puts "NoMemoryError: \#{e.message}"
    end
  RUBY

  private def in_child(operation)
    output, status = MemoryLimit.run(child_script(CHILD), SIZE, operation, load_path: [File.expand_path("../lib", __dir__)])

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    output
  end

  # ImageData.new copies bytes it cannot keep (an unfrozen String here),
  # which Ruby allocates.
  def test_new_raises_no_memory_error_for_a_copy_it_cannot_make
    assert_equal "NoMemoryError: failed to allocate memory\n", in_child("new")
  end

  # ImageData#debug reads the image's bytes where they are, and Ruby
  # allocates the text, about four bytes of it for each byte.
  def test_debug_raises_no_memory_error_for_a_text_it_cannot_make
    assert_equal "NoMemoryError: failed to allocate memory\n", in_child("debug")
  end
end
