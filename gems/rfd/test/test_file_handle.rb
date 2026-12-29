# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# FileHandle wraps a path and runs rfd's FileHandle code on it
# (ext/ferro_rfd_dylib/src/file_handle.rs).
class TestFileHandle < Minitest::Test
  include RfdSuite

  def setup
    @dir = Dir.mktmpdir("ferro-rfd")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  private def path(name = "notes.txt")
    File.join(@dir, name)
  end

  def test_a_handle_is_its_path
    handle = Ferro::Rfd::FileHandle.from(path)

    assert_equal path, handle.path
    assert_equal path, handle.inner
    assert_equal path, handle.to_path
    assert_equal "notes.txt", handle.file_name
    assert_predicate handle, :frozen?
  end

  # rfd has no FileHandle::new: Rust code outside rfd makes a handle through
  # From<PathBuf> (src/file_handle/native.rs:12-18, :105-109), which is
  # FileHandle.from, as translation.md's From row has it, and new is private.
  def test_from_makes_a_handle_and_new_is_private
    handle = Ferro::Rfd::FileHandle.from(path)

    assert_instance_of Ferro::Rfd::FileHandle, handle
    assert_equal path, handle.path
    error = assert_raises(NoMethodError) { Ferro::Rfd::FileHandle.new(path) }
    assert_match(/private method 'new' called for class Ferro::Rfd::FileHandle/, error.message)
  end

  # A copy of a handle is frozen, as the handle is, so Ractors share it too.
  # rfd derives no PartialEq for FileHandle (src/file_handle/native.rs:9),
  # so a copy is another handle, unequal to its original.
  def test_a_copy_of_a_handle_is_frozen
    handle = Ferro::Rfd::FileHandle.from(path)

    [handle.dup, handle.clone, Marshal.load(Marshal.dump(handle))].each do |copy|
      assert_predicate copy, :frozen?
      assert Ractor.shareable?(copy)
      assert_equal path, copy.path
      refute_equal handle, copy
    end
  end

  def test_a_handle_takes_any_object_with_to_path
    assert_equal path, Ferro::Rfd::FileHandle.from(Pathname.new(path)).path
  end

  # rfd's Debug is the path's (src/file_handle/native.rs:99-103);
  # inspect stays Ruby's.
  def test_debug_is_rfds_debug
    handle = Ferro::Rfd::FileHandle.from("/tmp/report.csv")

    assert_equal "\"/tmp/report.csv\"", handle.debug
    assert_match(%r{\A#<Ferro::Rfd::FileHandle:0x\h+ @path="/tmp/report.csv">\z}, handle.inspect)
  end

  # rfd's file_name is empty without a final component or for a name that
  # is not UTF-8 (src/file_handle/native.rs:20-27). A Unix path is any
  # bytes, so \xFF makes one that is not UTF-8. A Windows path goes to
  # rfd as UTF-8 (path_from_ruby in ext/ferro_rfd_dylib/src/lib.rs), so Ruby cannot pass a name that is not UTF-8, an unpaired
  # surrogate's bytes included, and raises EncodingError instead.
  def test_file_name_is_empty_where_rfd_has_none
    assert_equal "", Ferro::Rfd::FileHandle.from("/").file_name
    if PLATFORM == :windows
      surrogate = "C:\\tmp\\\xED\xA0\x80.txt"
      assert_raises(EncodingError) { Ferro::Rfd::FileHandle.from(surrogate).file_name }
      assert_raises(EncodingError) { Ferro::Rfd::FileHandle.from("C:\\tmp\\\xFF.txt".b).file_name }
    else
      assert_equal "", Ferro::Rfd::FileHandle.from("/tmp/\xFF.txt".b).file_name
    end
  end

  def test_ruby_file_methods_take_a_handle
    File.write(path, "hello")

    assert_equal "hello", File.read(Ferro::Rfd::FileHandle.from(path))
  end

  # rfd's read and write borrow the handle (src/file_handle/native.rs:41,
  # :65), so one handle serves both, and again.
  def test_write_then_read_round_trips_bytes
    handle = Ferro::Rfd::FileHandle.from(path)
    bytes = [0, 255, 10, 13].pack("C*")

    assert_nil handle.write(bytes).value
    read = handle.read.value

    assert_equal bytes, read
    assert_equal Encoding::BINARY, read.encoding
    assert_equal bytes, handle.read.value
  end

  # rfd unwraps the read (src/file_handle/native.rs:57), so a missing file
  # panics inside rfd; the panic arrives as Ferro::Rfd::Error, and uses
  # the Future up, as a panic ends an .await.
  def test_reading_a_missing_file_raises_rfds_panic
    future = Ferro::Rfd::FileHandle.from(path("missing")).read

    error = assert_raises(Ferro::Rfd::Error) { future.value }
    assert_match(/\Arfd panicked: called `Result::unwrap\(\)` on an `Err` value: /, error.message)
    assert_raises(IOError) { future.value }
  end

  def test_a_failed_write_raises_rubys_error_for_it
    future = Ferro::Rfd::FileHandle.from(path("missing/notes.txt")).write("x")

    if PLATFORM == :windows
      assert_raises(IOError) { future.value }
    else
      error = assert_raises(Errno::ENOENT) { future.value }
      assert_equal "No such file or directory - #{path('missing/notes.txt')}", error.message
    end
  end

  def test_write_takes_a_string
    error = assert_raises(TypeError) { Ferro::Rfd::FileHandle.from(path).write(42) }
    assert_equal "no implicit conversion of Integer into String", error.message
    error = assert_raises(TypeError) { Ferro::Rfd::FileHandle.from(path).write(nil) }
    assert_equal "no implicit conversion of nil into String", error.message
  end
end
