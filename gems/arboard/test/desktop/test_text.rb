# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Text and paths cross into arboard as Rust strings and paths
# (gems/arboard/docs/contributors/design.md, "Text and paths").
class TestText < Minitest::Test
  include ClipboardSuite

  def test_text_in_another_encoding_is_converted_to_utf8
    clipboard.set_text("caf\xE9".dup.force_encoding(Encoding::ISO_8859_1))

    assert_equal "café", clipboard.get_text
  end

  def test_ascii_bytes_are_text
    clipboard.set_text("plain".b)

    assert_equal "plain", clipboard.get_text
  end

  def test_invalid_utf8_raises_encoding_error
    assert_raises(EncodingError) { clipboard.set_text("\xFF".dup.force_encoding(Encoding::UTF_8)) }
  end

  def test_text_must_be_a_string
    error = assert_raises(TypeError) { clipboard.set_text(1) }

    assert_equal "no implicit conversion of Integer into String", error.message
  end

  def test_set_html_takes_its_alt_text_explicitly
    assert_raises(ArgumentError) { clipboard.set_html("<b>x</b>") }
  end

  def test_file_list_takes_pathnames
    readme = File.realpath(File.expand_path("../../README.rdoc", __dir__))

    clipboard.set.file_list([Pathname(readme)])

    assert_equal [native_path(readme)], clipboard.get.file_list
  end

  # An implicit array conversion, as an Array parameter takes in Ruby.
  def test_file_list_takes_anything_that_answers_to_ary
    readme = File.realpath(File.expand_path("../../README.rdoc", __dir__))
    paths = Object.new
    paths.define_singleton_method(:to_ary) { [readme] }

    clipboard.set.file_list(paths)

    assert_equal [native_path(readme)], clipboard.get.file_list
  end

  def test_file_list_skips_missing_files
    readme = File.realpath(File.expand_path("../../README.rdoc", __dir__))

    clipboard.set.file_list([readme, "/nonexistent/ferro-arboard"])

    assert_equal [native_path(readme)], clipboard.get.file_list
  end

  def test_a_file_list_of_only_missing_files_raises_conversion_failure
    error = assert_raises(Ferro::Arboard::Error::ConversionFailure) do
      clipboard.set.file_list(["/nonexistent/ferro-arboard"])
    end

    assert_equal CONVERSION_FAILURE, error.message
  end

  def test_file_list_takes_an_array_of_paths
    assert_raises(TypeError) { clipboard.set.file_list("README.rdoc") }
    assert_raises(TypeError) { clipboard.set.file_list([1]) }
  end

  # Ruby's own rule for a path (File.path) refuses a NUL byte, so the whole
  # list is refused where arboard would leave the path out
  # (arboard 3.7.0 src/platform/linux/mod.rs:81-92). Nothing reaches the
  # clipboard, and the Set is still unused.
  def test_a_path_holding_a_nul_byte_refuses_the_whole_list
    readme = File.realpath(File.expand_path("../../README.rdoc", __dir__))
    clipboard.set_text("kept")
    set = clipboard.set

    error = assert_raises(ArgumentError) { set.file_list([readme, "bad\0name"]) }

    assert_match(/null byte/, error.message)
    assert_equal "kept", clipboard.get_text

    set.file_list([readme])

    assert_equal [native_path(readme)], clipboard.get.file_list
  end

  def test_reading_files_from_text_raises_content_not_available
    clipboard.set_text("no files here")

    assert_raises(Ferro::Arboard::Error::ContentNotAvailable) { clipboard.get.file_list }
  end

  # arboard's test_decoding_uri_list (src/platform/linux/mod.rs:465-483)
  # decodes file:// URIs whose names hold a backslash, a question mark, and
  # a space; Linux writes a file list as such URIs, percent-encoding those
  # and a percent sign (mod.rs:61-93). Here the names make the round trip
  # through a real clipboard. Windows allows neither a backslash nor a
  # question mark in a file's name, so it round-trips the rest.
  ESCAPED_NAMES = {
    windows: ["bar.log", "white space.txt", "100%.txt"],
    other: ["bar.log", "test\\.txt", "foo?.png", "white space.txt", "100%.txt"],
  }.freeze

  def test_file_names_a_uri_list_escapes_round_trip
    names = ESCAPED_NAMES.fetch((PLATFORM == :windows) ? :windows : :other)
    Dir.mktmpdir("ferro-arboard-names") do |dir|
      paths = names.map { |name| File.join(dir, name).tap { |path| File.write(path, "") } }

      clipboard.set.file_list(paths)

      assert_equal names, clipboard.get.file_list.map { |path| File.basename(path) }
    end
  end

  # Through Wayland's protocol a text read takes any text type, and a file
  # list is text/uri-list (wl-clipboard-rs src/utils.rs:33-39), so it reads
  # the list's URIs. On macOS and X11 a file list holds no text. Windows keeps
  # what was there, as the next test says.
  def test_a_text_read_after_a_file_list
    skip "see the Windows test below" if PLATFORM == :windows

    readme = File.realpath(File.expand_path("../../README.rdoc", __dir__))

    clipboard.set.file_list([readme])

    if ClipboardSuite.wayland?
      assert_equal "file://#{readme}", clipboard.get_text
    else
      assert_raises(Ferro::Arboard::Error::ContentNotAvailable) { clipboard.get_text }
    end
  end

  # arboard's Windows Set#file_list adds CF_HDROP and empties nothing
  # (arboard 3.7.0 src/platform/windows.rs:729-785; only Set#image calls
  # empty, :716), and its text read takes CF_UNICODETEXT if present
  # (:585-592), so text set before a file list is still there after it.
  # The answer thus depends on what the clipboard held, which this test
  # fixes by setting the text itself.
  def test_a_windows_file_list_keeps_the_text_set_before_it
    skip "windows only" unless PLATFORM == :windows

    readme = File.realpath(File.expand_path("../../README.rdoc", __dir__))

    clipboard.set_text("before")
    clipboard.set.file_list([readme])

    assert_equal "before", clipboard.get_text
  end

  def test_the_empty_string_round_trips
    clipboard.set_text("")

    assert_equal "", clipboard.get_text
  end

  # Text keeps its NUL characters, except that a read on Windows stops at
  # the first one (clipboard-win 5.4.3 src/raw.rs:541-545).
  def test_nul_characters_are_kept_except_by_a_windows_read
    clipboard.set_text("before\0after")

    assert_equal((PLATFORM == :windows) ? "before" : "before\0after", clipboard.get_text)
  end

  # A path reaches arboard as a Rust path: on Unix the String's bytes as
  # they are, and on Windows only once converted to UTF-8, which a binary
  # String with a byte over 127 cannot be (ext/ferro_arboard/src/lib.rs,
  # path_from_ruby). On Unix no file has that name, so the list holds no
  # file.
  def test_a_path_that_is_not_utf8_raises_encoding_error_only_on_windows
    path = "/nonexistent/ferro-arboard-\xFF".b

    if PLATFORM == :windows
      assert_raises(EncodingError) { clipboard.set.file_list([path]) }
    else
      assert_raises(Ferro::Arboard::Error::ConversionFailure) { clipboard.set.file_list([path]) }
    end
  end
end
