# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# How the gem makes Windows find a DLL beside an extension, on each of
# Ruby's two Windows builds, given the facts of the machine as values.
class TestDllFolders < Minitest::Test
  include RuntimeSuite

  DllFolders = Ferro::Runtime.const_get(:DllFolders)

  # RubyInstaller::Runtime, as far as the gem uses it.
  class FakeInstaller
    attr_reader :added

    def initialize
      @added = []
    end

    def add_dll_directory(path)
      @added << path
      Object.new
    end
  end

  private def folders(windows: true, installer: nil, env: { "PATH" => "C:\\Windows" })
    DllFolders.new(windows:, ruby_installer: installer, env:)
  end

  def test_rubyinstallers_ruby_adds_the_folder_to_its_dll_search
    installer = FakeInstaller.new
    env = { "PATH" => "C:\\Windows" }

    assert_nil folders(installer:, env:).add("C:/gems/ferro-url/lib/ferro/url")
    assert_equal ["C:\\gems\\ferro-url\\lib\\ferro\\url"], installer.added
    assert_equal({ "PATH" => "C:\\Windows" }, env)
  end

  def test_a_windows_ruby_without_rubyinstaller_searches_the_folder_first_on_path
    env = { "PATH" => "C:\\Windows" }
    folders(env:).add("C:/gems/ferro-url/lib/ferro/url")

    first, rest = env.fetch("PATH").split(";", 2)

    assert_match(/\AC:\\gems\\ferro-url\\lib\\ferro\\url\z/, first)
    assert_equal "C:\\Windows", rest
  end

  def test_an_empty_path_becomes_the_folder
    env = {}
    folders(env:).add("C:/gems/ferro-url/lib")

    assert_match(/\AC:\\gems\\ferro-url\\lib\z/, env.fetch("PATH"))
  end

  def test_a_folder_is_added_once
    installer = FakeInstaller.new
    added = folders(installer:)
    added.add("C:/gems/a")
    added.add("C:/gems/a")

    assert_equal 1, installer.added.size
  end

  def test_elsewhere_nothing_is_added
    installer = FakeInstaller.new
    env = { "PATH" => "/usr/bin" }
    folders(windows: false, installer:, env:).add("/gems/a")

    assert_empty installer.added
    assert_equal({ "PATH" => "/usr/bin" }, env)
  end

  def test_a_nil_folder_adds_nothing
    env = { "PATH" => "C:\\Windows" }

    assert_nil folders(env:).add(nil)
    assert_equal({ "PATH" => "C:\\Windows" }, env)
  end

  def test_this_process_adds_through_rubyinstaller_where_it_has_one
    process = DllFolders.for_this_process

    assert_equal Gem.win_platform?, process.instance_variable_get(:@windows)
    assert_same defined?(RubyInstaller::Runtime) ? RubyInstaller::Runtime : nil, process.instance_variable_get(:@ruby_installer)
  end

  def test_an_extension_loads_from_its_own_folder
    assert_equal "/gems/a/lib/ferro/a", DllFolders.native_folder([:so, "/gems/a/lib/ferro/a/a.so"])
  end

  def test_a_precompiled_gems_extension_loads_from_the_folder_of_its_ruby_abi
    assert_equal "/gems/a/lib/ferro/a/4.0.0", DllFolders.native_folder([:rb, "/gems/a/lib/ferro/a/a.rb"], "4.0.0")
  end

  def test_an_extension_ruby_cannot_find_has_no_folder
    assert_nil DllFolders.native_folder(nil)
  end

  def test_the_public_method_adds_through_the_process
    assert_nil Ferro::Runtime.add_dll_directory(nil)
  end
end
