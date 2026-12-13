# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"

# The code these tests cover is compiled for every system but Windows and
# macOS, so the file runs on those systems and nowhere else.
return unless DirsSuite::PLATFORM == :xdg

# The XDG rules, which dirs follows on Linux and every system but Windows
# and macOS: each base folder from its variable where that holds an
# absolute path, else under HOME (dirs 7.0.0 src/lin.rs:6-16), and each
# user folder from user-dirs.dirs (src/lin.rs:18-26; dirs-sys 0.5.0
# src/lib.rs:101-134, src/xdg_user_dirs.rs). The cases are dirs-sys's own
# tests (src/xdg_user_dirs.rs:169-247), run through the gem.
class TestXdg < Minitest::Test
  include DirsSuite

  # Each base folder's variable, and the folder under HOME it falls back
  # to, by the functions that read it.
  BASE = {
    cache_dir: ["XDG_CACHE_HOME", ".cache"],
    config_dir: ["XDG_CONFIG_HOME", ".config"],
    config_local_dir: ["XDG_CONFIG_HOME", ".config"],
    data_dir: ["XDG_DATA_HOME", ".local/share"],
    data_local_dir: ["XDG_DATA_HOME", ".local/share"],
    executable_dir: ["XDG_BIN_HOME", ".local/bin"],
    preference_dir: ["XDG_CONFIG_HOME", ".config"],
    state_dir: ["XDG_STATE_HOME", ".local/state"],
  }.freeze

  # Each user folder's key in user-dirs.dirs, between XDG_ and _DIR.
  USER = {
    audio_dir: "MUSIC",
    desktop_dir: "DESKTOP",
    document_dir: "DOCUMENTS",
    download_dir: "DOWNLOAD",
    picture_dir: "PICTURES",
    public_dir: "PUBLICSHARE",
    template_dir: "TEMPLATES",
    video_dir: "VIDEOS",
  }.freeze

  # Every variable dirs reads on these systems, unset for each test, so
  # what the machine's session sets reaches none.
  VARIABLES = %w[XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_BIN_HOME XDG_STATE_HOME XDG_RUNTIME_DIR].freeze

  def test_each_base_folder_answers_its_variable_where_it_is_absolute
    in_home do |home|
      BASE.each do |name, (variable, _)|
        with_env(variable => "#{home}/from-#{variable}") do
          assert_equal "#{home}/from-#{variable}", Dirs.public_send(name), name
        end
      end
    end
  end

  def test_each_base_folder_falls_back_under_home_where_its_variable_is_unset
    in_home do |home|
      BASE.each { |name, (_, under)| assert_equal "#{home}/#{under}", Dirs.public_send(name), name }
    end
  end

  # A relative path, or an empty one, is not absolute, so dirs ignores it.
  def test_each_base_folder_ignores_a_variable_that_is_relative_or_empty
    in_home do |home|
      BASE.each do |name, (variable, under)|
        ["relative/cache", ""].each do |value|
          with_env(variable => value) { assert_equal "#{home}/#{under}", Dirs.public_send(name), name }
        end
      end
    end
  end

  def test_runtime_dir_answers_its_variable_where_it_is_absolute_and_nil_otherwise
    in_home do |home|
      assert_nil Dirs.runtime_dir
      with_env("XDG_RUNTIME_DIR" => "relative") { assert_nil Dirs.runtime_dir }
      with_env("XDG_RUNTIME_DIR" => "#{home}/run") { assert_equal "#{home}/run", Dirs.runtime_dir }
    end
  end

  # font_dir is data_dir's fonts folder, and has no variable of its own.
  def test_font_dir_is_the_fonts_folder_of_the_data_folder
    in_home do |home|
      assert_equal "#{home}/.local/share/fonts", Dirs.font_dir
      with_env("XDG_DATA_HOME" => "#{home}/data") { assert_equal "#{home}/data/fonts", Dirs.font_dir }
    end
  end

  def test_each_user_folder_answers_its_line_relative_to_home_or_absolute
    in_home do |home|
      write_user_dirs(home, USER.values.map { |key| %(XDG_#{key}_DIR="$HOME/#{key.downcase}") })

      USER.each { |name, key| assert_equal "#{home}/#{key.downcase}", Dirs.public_send(name), name }
      write_user_dirs(home, [%(XDG_MUSIC_DIR="/media/music")])

      assert_equal "/media/music", Dirs.audio_dir
    end
  end

  # dirs-sys's test_parse_user_dirs, through the gem: a folder pointed at
  # HOME is turned off, and a value that is neither under $HOME/ nor
  # absolute, or not in double quotes, is no folder.
  def test_a_user_folder_is_nil_where_its_line_is_missing_off_or_malformed
    in_home do |home|
      assert_nil Dirs.audio_dir

      write_user_dirs(home, [
        %(XDG_DESKTOP_DIR="$HOME/Desktop"),
        %(XDG_DOWNLOAD_DIR="$HOME/Downloads"),
        %(XDG_TEMPLATES_DIR=""),
        %(XDG_PUBLICSHARE_DIR="$HOME"),
        %(XDG_DOCUMENTS_DIR="$HOME/"),
        %(XDG_PICTURES_DIR="/home/eve/pics"),
        %(XDG_VIDEOS_DIR="$HOxyzME/Videos"),
        %(XDG_MUSIC_DIR=music),
      ])

      assert_equal "#{home}/Desktop", Dirs.desktop_dir
      assert_equal "#{home}/Downloads", Dirs.download_dir
      assert_equal "/home/eve/pics", Dirs.picture_dir
      %i[template_dir public_dir document_dir video_dir audio_dir].each { |name| assert_nil Dirs.public_send(name), name }
    end
  end

  # dirs-sys reads the file under XDG_CONFIG_HOME where it is absolute.
  def test_user_dirs_is_read_from_the_config_folder
    in_home do |home|
      with_env("XDG_CONFIG_HOME" => "#{home}/elsewhere") do
        write_user_dirs("#{home}/elsewhere", [%(XDG_MUSIC_DIR="$HOME/Tunes")], config: ".")

        assert_equal "#{home}/Tunes", Dirs.audio_dir
      end
    end
  end

  # dirs-sys unescapes a value by the shell's rules for double quotes,
  # as xdg-user-dirs-update writes them (src/xdg_user_dirs.rs:119-140).
  def test_a_user_folder_is_unescaped_as_the_shell_would
    in_home do |home|
      write_user_dirs(home, [%(XDG_MUSIC_DIR="$HOME/x\\\\y\\$z\\`")])

      assert_equal "#{home}/x\\y$z`", Dirs.audio_dir
    end
  end

  # dirs-sys slices a key of exactly XDG_DIR from 4 to 3, and a value of
  # one double quote from 1 to 0, and Rust panics on each
  # (src/xdg_user_dirs.rs:34-35, :52-54). The panic would end the process,
  # so the gem raises RangeError with Rust's text, as String#[]= raises
  # RangeError for a range it cannot cut.
  def test_a_line_dirs_slices_backward_raises_range_error_with_rusts_text
    in_home do |home|
      write_user_dirs(home, [%(XDG_DIR="$HOME/x")])
      error = assert_raises(RangeError) { Dirs.desktop_dir }

      assert_equal "slice index starts at 4 but ends at 3", error.message

      write_user_dirs(home, [%(XDG_MUSIC_DIR= " \t)])
      error = assert_raises(RangeError) { Dirs.audio_dir }

      assert_equal "slice index starts at 1 but ends at 0", error.message
      assert_nil Dirs.desktop_dir
    end
  end

  # A line after the one dirs looks for is never read.
  def test_a_line_dirs_slices_backward_after_the_folder_asked_for_raises_nothing
    in_home do |home|
      write_user_dirs(home, [%(XDG_MUSIC_DIR="$HOME/Music"), %(XDG_DIR="$HOME/x")])

      assert_equal "#{home}/Music", Dirs.audio_dir

      write_user_dirs(home, [%(XDG_MUSIC_DIR="$HOME/Music"), %(XDG_MUSIC_DIR=")])

      assert_equal "#{home}/Music", Dirs.audio_dir
    end
  end

  # A line dirs skips for the folder does not stop the read, so a line it
  # slices backward after the skipped one still raises (src/xdg_user_dirs.rs:
  # 52-72, :85-87).
  def test_a_line_dirs_slices_backward_after_a_line_it_skips_for_the_folder_raises
    in_home do |home|
      write_user_dirs(home, [%(XDG_MUSIC_DIR="$HOME/"), %(XDG_DIR="x"), %(XDG_MUSIC_DIR="$HOME/Tunes")])
      error = assert_raises(RangeError) { Dirs.audio_dir }

      assert_equal "slice index starts at 4 but ends at 3", error.message

      write_user_dirs(home, [%(XDG_MUSIC_DIR=music), %(XDG_MUSIC_DIR=")])
      error = assert_raises(RangeError) { Dirs.audio_dir }

      assert_equal "slice index starts at 1 but ends at 0", error.message
    end
  end

  # dirs-sys skips a line for the folder whose value is in no double
  # quotes, is "$HOME/", or is neither under $HOME/ nor absolute, reads on
  # to the next line for the folder, uses the first that qualifies, and
  # reads no further (src/xdg_user_dirs.rs:52-72, :85-87).
  def test_the_first_line_dirs_uses_for_a_folder_counts_and_it_reads_none_after_it
    in_home do |home|
      write_user_dirs(home, [
        %(XDG_MUSIC_DIR=music),
        %(XDG_MUSIC_DIR="$HOME/"),
        %(XDG_MUSIC_DIR="relative"),
        %(XDG_MUSIC_DIR="$HOME/Tunes"),
        %(XDG_MUSIC_DIR="$HOME/Later"),
        %(XDG_DIR="$HOME/x"),
      ])

      assert_equal "#{home}/Tunes", Dirs.audio_dir
    end
  end

  private def in_home
    in_folder do |home|
      with_env(VARIABLES.to_h { |name| [name, nil] }.merge("HOME" => home)) { yield home }
    end
  end

  # Writes +lines+ as user-dirs.dirs in +home+'s +config+ folder.
  private def write_user_dirs(home, lines, config: ".config")
    folder = File.join(home, config)
    FileUtils.mkdir_p(folder)
    File.binwrite(File.join(folder, "user-dirs.dirs"), lines.map { |line| "#{line}\n" }.join)
  end
end
