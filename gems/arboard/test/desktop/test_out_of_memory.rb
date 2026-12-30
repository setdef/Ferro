# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# A write's copy of a caller's String that runs out of memory raises
# NoMemoryError, as Ruby's own copy does, where Rust's allocator would end
# the process (setdef/Ferro#450). Each case runs in a child that opens a
# clipboard and holds a String of SIZE bytes, then limits itself to half as
# much again (MemoryLimit), so the copy fails before the write reaches the
# clipboard, and the child goes on.
class TestDesktopOutOfMemory < Minitest::Test
  include ClipboardSuite

  SIZE = 32 << 20

  CHILD = <<~RUBY
    require "ferro/arboard"
    require "tasks/memory_limit"
    size = Integer(ARGV.fetch(0))
    clipboard = Ferro::Arboard::Clipboard.new
    work = case ARGV.fetch(1)
    when "text"
      text = "\\0" * size
      -> { clipboard.set_text(text) }
    when "html"
      html = "\\0" * size
      -> { clipboard.set_html(html, nil) }
    when "image"
      image = Ferro::Arboard::ImageData.new(width: size / 4, height: 1, bytes: ("\\0".b * size).freeze)
      -> { clipboard.set_image(image) }
    when "file_list"
      path = "a" * size
      -> { clipboard.set.file_list([path]) }
    end
    MemoryLimit.hold(size / 2)
    begin
      work.call
      puts "finished"
    rescue NoMemoryError => e
      puts "NoMemoryError: \#{e.message}"
    end
  RUBY

  %w[text html image file_list].each do |operation|
    define_method("test_#{operation}_raises_no_memory_error_for_a_copy_it_cannot_make") do
      output, status = MemoryLimit.run(child_script(CHILD), SIZE, operation, load_path: [File.expand_path("../../lib", __dir__)])

      assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
      assert_equal "NoMemoryError: failed to allocate memory\n", output
    end
  end
end
