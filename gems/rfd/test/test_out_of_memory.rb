# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# A native copy of a caller's String that runs out of memory raises
# NoMemoryError, as Ruby's own copy does, where Rust's allocator would end
# the process (setdef/Ferro#450). Each case runs in a child that holds a
# String of SIZE bytes, then limits itself to half as much again
# (MemoryLimit), so the copy fails and the child goes on. No case shows a
# dialog: a terminal method that copies for rfd is asked for its `debug`
# text instead, which makes the same copies of the settings.
class TestOutOfMemory < Minitest::Test
  include RfdSuite

  SIZE = 32 << 20

  CHILD = <<~RUBY
    require "ferro/rfd"
    require "tmpdir"
    require "tasks/memory_limit"
    size = Integer(ARGV.fetch(0))
    source = "a" * size
    work = case ARGV.fetch(1)
    when "set_title"
      dialog = Ferro::Rfd::FileDialog.new
      -> { dialog.set_title(source) }
    when "write"
      handle = Ferro::Rfd::FileHandle.from(File.join(Dir.tmpdir, "ferro-rfd-never-written"))
      -> { handle.write(source) }
    when "path"
      dialog = Ferro::Rfd::FileDialog.new.set_directory(source)
      -> { dialog.debug }
    when "debug"
      dialog = Ferro::Rfd::MessageDialog.new.set_description(source)
      -> { dialog.debug }
    end
    MemoryLimit.hold(ARGV.fetch(1) == "debug" ? size * 3 / 2 : size / 2)
    begin
      work.call
      puts "finished"
    rescue NoMemoryError => e
      puts "NoMemoryError: \#{e.message}"
    end
  RUBY

  private def in_child(operation)
    output, status = MemoryLimit.run(CHILD, SIZE, operation, load_path: LIBS, env: UNBUNDLED)

    assert_predicate status, :success?, "the child ended with #{status.inspect}: #{output}"
    output
  end

  # A setter's frozen copy of a text, which Ruby allocates.
  def test_a_setter_raises_no_memory_error_for_the_copy_it_keeps
    assert_equal "NoMemoryError: failed to allocate memory\n", in_child("set_title")
  end

  # FileHandle#write copies the bytes once, into the buffer its Future
  # holds, and Rust must own that buffer.
  def test_write_raises_no_memory_error_for_the_copy_it_holds
    assert_equal "NoMemoryError: failed to allocate memory\n", in_child("write")
  end

  # A path is copied for rfd as the terminal method replays it, which the
  # debug text does too.
  def test_a_path_raises_no_memory_error_for_the_copy_rfd_takes
    assert_equal "NoMemoryError: failed to allocate memory\n", in_child("path")
  end

  # The settings move into rfd's setters, so the copy the call makes of the
  # description fits the room, and the text Ruby grows for `debug`, a little
  # longer than the description, does not.
  def test_debug_raises_no_memory_error_for_a_text_it_cannot_make
    assert_equal "NoMemoryError: failed to allocate memory\n", in_child("debug")
  end
end
