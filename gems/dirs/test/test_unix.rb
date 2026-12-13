# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "etc"

# Linux and macOS read HOME, and the password database where HOME is
# unset or empty (dirs-sys 0.5.0 src/lib.rs:33-70); Windows asks for its
# profile folder instead. The code these tests cover is compiled on Unix
# only, so the file runs there and nowhere else. Windows' counterpart is
# in test_windows.rb.
return if DirsSuite::PLATFORM == :windows

# The home folder, which every other folder but the Known Folders is
# under (dirs 7.0.0 src/lib.rs:46-76; dirs-sys 0.5.0 src/lib.rs:33-70).
class TestHomeDir < Minitest::Test
  include DirsSuite

  def test_home_dir_answers_home_where_it_is_set
    in_folder do |folder|
      with_env("HOME" => folder) { assert_equal folder, Dirs.home_dir }
    end
  end

  def test_home_dir_reads_the_password_database_where_home_is_empty
    with_env("HOME" => "") { assert_equal Etc.getpwuid(Process.uid).dir, Dirs.home_dir }
  end

  def test_home_dir_reads_the_password_database_where_home_is_unset
    with_env("HOME" => nil) { assert_equal Etc.getpwuid(Process.uid).dir, Dirs.home_dir }
  end

  # A Unix path is bytes, and HOME may hold bytes that are not UTF-8, so
  # the String holds them as they are, in the filesystem encoding, as
  # Dir.home answers them.
  def test_home_dir_keeps_the_bytes_of_home_in_the_filesystem_encoding
    home = "/home/caf\xE9".b
    with_env("HOME" => home) do
      answer = Dirs.home_dir

      assert_equal home, answer.b
      assert_equal Encoding.find("filesystem"), answer.encoding
    end
  end

  # The filesystem encoding follows the locale, so a child Ruby in the C
  # locale, where it is US-ASCII on Linux and macOS, tells a String in it
  # from one in UTF-8, which a Ruby in a UTF-8 locale cannot.
  def test_home_dir_is_in_the_filesystem_encoding_of_the_locale
    encodings = in_child(%q([Ferro::Dirs.home_dir.encoding.name, Encoding.find("filesystem").name]), "LC_ALL" => "C")

    assert_equal ["US-ASCII", "US-ASCII"], encodings
  end
end
