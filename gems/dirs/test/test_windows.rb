# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The code these tests cover is compiled on Windows only, so the file runs
# there and nowhere else.
return unless DirsSuite::PLATFORM == :windows

require "fiddle/import"

# Windows' Known Folders, which dirs asks SHGetKnownFolderPath for, and
# nil for the four folders Windows has no counterpart of (dirs 7.0.0
# src/win.rs:5-25; dirs-sys 0.5.0 src/lib.rs:150-212). The test asks
# Windows for each folder itself, through Fiddle, and compares.
class TestWindows < Minitest::Test
  include DirsSuite

  # Each function's Known Folder, by its FOLDERID, as windows-sys 0.101.0
  # spells the GUID (src/Windows/Win32/UI/Shell/mod.rs).
  KNOWN = {
    home_dir: 0x5e6c858f_0e22_4760_9afe_ea3317b67173, # FOLDERID_Profile
    cache_dir: 0xf1b32785_6fba_4fcf_9d55_7b8e7f157091, # FOLDERID_LocalAppData
    config_dir: 0x3eb685db_65f9_4cf6_a03a_e3ef65729f3d, # FOLDERID_RoamingAppData
    config_local_dir: 0xf1b32785_6fba_4fcf_9d55_7b8e7f157091,
    data_dir: 0x3eb685db_65f9_4cf6_a03a_e3ef65729f3d,
    data_local_dir: 0xf1b32785_6fba_4fcf_9d55_7b8e7f157091,
    preference_dir: 0x3eb685db_65f9_4cf6_a03a_e3ef65729f3d,
    audio_dir: 0x4bd8d571_6d19_48d3_be97_422220080e43, # FOLDERID_Music
    desktop_dir: 0xb4bfcc3a_db2c_424c_b029_7fe99a87c641, # FOLDERID_Desktop
    document_dir: 0xfdd39ad0_238f_46af_adb4_6c85480369c7, # FOLDERID_Documents
    download_dir: 0x374de290_123f_4565_9164_39c4925e467b, # FOLDERID_Downloads
    picture_dir: 0x33e28130_4e1e_4676_835a_98395c3bc3bb, # FOLDERID_Pictures
    public_dir: 0xdfdf76a2_c82a_4d63_906a_5644ac457385, # FOLDERID_Public
    template_dir: 0xa63293e8_664e_48db_a079_df759e0509f7, # FOLDERID_Templates
    video_dir: 0x18989b1d_99b5_455b_841c_ab7c74e4ddfc, # FOLDERID_Videos
  }.freeze

  NONE = %i[executable_dir runtime_dir state_dir font_dir].freeze

  # Windows' profile folder, FOLDERID_Profile, comes from the system, not
  # from HOME. Linux and macOS read HOME (test_unix.rb).
  def test_home_dir_answers_the_profile_folder_whatever_home_says
    with_env("HOME" => "C:\\elsewhere") do
      assert_equal ENV.fetch("USERPROFILE"), Dirs.home_dir
      assert_equal Encoding::UTF_8, Dirs.home_dir.encoding
    end
  end

  def test_each_folder_is_the_known_folder_windows_answers
    KNOWN.each do |name, folder_id|
      expected = known_folder(folder_id)

      refute_nil expected, name
      assert_equal expected, Dirs.public_send(name), name
      assert_equal Encoding::UTF_8, Dirs.public_send(name).encoding, name
    end
  end

  NATIVE = Dirs.const_get(:Native)

  # A Windows path is UTF-16 and may hold a lone surrogate, which UTF-8
  # cannot, so the String has U+FFFD there, as Dir.home's answer does
  # (Ruby v4.0.10 win32/file.c:264-275). The private Native hook
  # path_from_utf16 exists only in the repository's build (the test-hooks
  # feature, .agents/skills/bind-crate/SKILL.md, Test hooks).
  def test_a_lone_surrogate_in_a_path_becomes_the_replacement_character
    path = NATIVE.__send__(:path_from_utf16, [0x43, 0x3a, 0x5c, 0xd800, 0x61, 0x5c, 0xdc00])

    assert_equal "C:\\\uFFFDa\\\uFFFD", path
    assert_equal Encoding::UTF_8, path.encoding
    assert_predicate path, :valid_encoding?
  end

  # A surrogate pair is one character, not two replacements.
  def test_a_surrogate_pair_in_a_path_is_one_character
    assert_equal "C:\\\u{1F980}", NATIVE.__send__(:path_from_utf16, [0x43, 0x3a, 0x5c, 0xd83e, 0xdd80])
  end

  # dirs reads no XDG variable on Windows.
  def test_four_folders_are_nil
    with_env("XDG_BIN_HOME" => "C:\\bin", "XDG_RUNTIME_DIR" => "C:\\run", "XDG_STATE_HOME" => "C:\\state",
      "XDG_DATA_HOME" => "C:\\data") do
      NONE.each { |name| assert_nil Dirs.public_send(name), name }
    end
  end

  # The path of the Known Folder +folder_id+, a GUID as one Integer, as
  # SHGetKnownFolderPath answers it with no flags, or nil where it fails.
  private def known_folder(folder_id)
    hex = folder_id.to_s(16).rjust(32, "0")
    guid = [hex[0, 8].hex, hex[8, 4].hex, hex[12, 4].hex].pack("Vvv") + [hex[16, 16]].pack("H*")
    out = Fiddle::Pointer.malloc(Fiddle::SIZEOF_VOIDP, Fiddle::RUBY_FREE)
    return nil unless KnownFolders.SHGetKnownFolderPath(guid, 0, nil, out).zero?

    wide = out.ptr
    units = 0
    units += 1 until wide[units * 2, 2] == "\0\0".b
    wide[0, units * 2].force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8)
  ensure
    KnownFolders.CoTaskMemFree(wide) if wide
  end

  # Windows' Known Folder API, from shell32 and ole32.
  module KnownFolders
    extend Fiddle::Importer

    dlload "shell32.dll", "ole32.dll"
    extern "int SHGetKnownFolderPath(void*, unsigned int, void*, void*)"
    extern "void CoTaskMemFree(void*)"
  end
end
