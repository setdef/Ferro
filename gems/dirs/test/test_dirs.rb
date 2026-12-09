# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "etc"

# What every function answers on every system: a new String, or nil.
class TestDirs < Minitest::Test
  include DirsSuite

  def test_the_module_answers_each_of_dirss_functions
    assert_equal FUNCTIONS.sort, Dirs.singleton_methods.sort
  end

  def test_each_function_answers_a_string_or_nil
    FUNCTIONS.each do |name|
      answer = Dirs.public_send(name)

      assert answer.nil? || answer.is_a?(String), "#{name} answered #{answer.inspect}"
    end
  end

  def test_each_function_takes_no_argument
    FUNCTIONS.each do |name|
      assert_raises(ArgumentError) { Dirs.public_send(name, "alice") }
    end
  end

  # A Rust caller owns the PathBuf it gets, so each call answers a String
  # of its own that the caller may change.
  def test_each_answer_is_a_new_string_the_caller_may_change
    first = Dirs.home_dir
    second = Dirs.home_dir

    refute_predicate first, :frozen?
    refute_same first, second
    first << "/more"

    refute_equal first, Dirs.home_dir
  end
end

# The home folder, which every other folder but the Known Folders is
# under (dirs 7.0.0 src/lib.rs:46-76; dirs-sys 0.5.0 src/lib.rs:33-70).
class TestHomeDir < Minitest::Test
  include DirsSuite

  def test_home_dir_answers_home_where_it_is_set_on_unix
    only_unix
    in_folder do |folder|
      with_env("HOME" => folder) { assert_equal folder, Dirs.home_dir }
    end
  end

  def test_home_dir_reads_the_password_database_where_home_is_empty_on_unix
    only_unix
    with_env("HOME" => "") { assert_equal Etc.getpwuid(Process.uid).dir, Dirs.home_dir }
  end

  def test_home_dir_reads_the_password_database_where_home_is_unset_on_unix
    only_unix
    with_env("HOME" => nil) { assert_equal Etc.getpwuid(Process.uid).dir, Dirs.home_dir }
  end

  # A Unix path is bytes, and HOME may hold bytes that are not UTF-8, so
  # the String holds them as they are, in the filesystem encoding, as
  # Dir.home answers them.
  def test_home_dir_keeps_the_bytes_of_home_in_the_filesystem_encoding_on_unix
    only_unix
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
  def test_home_dir_is_in_the_filesystem_encoding_of_the_locale_on_unix
    only_unix
    encodings = in_child(%q([Ferro::Dirs.home_dir.encoding.name, Encoding.find("filesystem").name]), "LC_ALL" => "C")

    assert_equal ["US-ASCII", "US-ASCII"], encodings
  end

  # Windows' profile folder, FOLDERID_Profile, comes from the system, not
  # from HOME.
  def test_home_dir_answers_the_profile_folder_whatever_home_says_on_windows
    only_on :windows
    with_env("HOME" => "C:\\elsewhere") do
      assert_equal ENV.fetch("USERPROFILE"), Dirs.home_dir
      assert_equal Encoding::UTF_8, Dirs.home_dir.encoding
    end
  end

  private def only_unix
    skip "Unix only; dirs asks Windows for its profile folder here" if PLATFORM == :windows
  end
end
