# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The code these tests cover is compiled on macOS only, so the file runs
# there and nowhere else.
return unless DirsSuite::PLATFORM == :macos

# macOS's Standard Directories, each a fixed folder under HOME, and nil
# for the four folders macOS has no counterpart of (dirs 7.0.0
# src/mac.rs:5-27). dirs reads no XDG variable there.
class TestMacos < Minitest::Test
  include DirsSuite

  UNDER_HOME = {
    cache_dir: "Library/Caches",
    config_dir: "Library/Application Support",
    config_local_dir: "Library/Application Support",
    data_dir: "Library/Application Support",
    data_local_dir: "Library/Application Support",
    preference_dir: "Library/Preferences",
    audio_dir: "Music",
    desktop_dir: "Desktop",
    document_dir: "Documents",
    download_dir: "Downloads",
    font_dir: "Library/Fonts",
    picture_dir: "Pictures",
    public_dir: "Public",
    video_dir: "Movies",
  }.freeze

  NONE = %i[executable_dir runtime_dir state_dir template_dir].freeze

  def test_each_folder_is_its_standard_directory_under_home
    in_folder do |home|
      with_env("HOME" => home, "XDG_CACHE_HOME" => "#{home}/xdg") do
        UNDER_HOME.each { |name, under| assert_equal "#{home}/#{under}", Dirs.public_send(name), name }
      end
    end
  end

  def test_four_folders_are_nil
    with_env("XDG_RUNTIME_DIR" => "/tmp", "XDG_STATE_HOME" => "/tmp") do
      NONE.each { |name| assert_nil Dirs.public_send(name), name }
    end
  end
end
