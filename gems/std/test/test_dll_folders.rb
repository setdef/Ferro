# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "tasks/windows_dll"

# How the gem has Windows load the DLLs beside an extension before the
# extension, given the facts of the machine as values.
class TestDllFolders < Minitest::Test
  include StdSuite

  DllFolders = Ferro::Std.const_get(:DllFolders)

  # Has a child's process limit its DLL search to where
  # SetDefaultDllDirectories has Windows look, which leaves out PATH, as a
  # program does to keep other programs' DLLs out. No other system has such a
  # search to limit.
  LIMIT_DLL_SEARCH = Gem.win_platform? ? <<~RUBY : ""
    require "fiddle"
    limit = Fiddle::Function.new(Fiddle.dlopen("kernel32.dll")["SetDefaultDllDirectories"], [Fiddle::TYPE_INT], Fiddle::TYPE_INT)
    load_library_search_default_dirs = 0x1000
    raise "the DLL search isn't limited" if limit.call(load_library_search_default_dirs).zero?
  RUBY

  def setup
    @loaded = []
    @folder = Dir.mktmpdir("ferro-std-folder")
  end

  def teardown
    FileUtils.remove_entry(@folder)
  end

  # What adds a folder on Windows, or elsewhere where +windows+ is false, and
  # records the path of each DLL it loads, for which Windows answers +error+.
  private def folders(windows: true, error: 0)
    DllFolders.new(windows:, load_library: lambda { |path|
      @loaded << path
      error
    })
  end

  private def write(*names)
    names.each { |name| File.write(File.join(@folder, name), "") }
  end

  # LoadLibraryExW takes the path with Windows' separators
  # (ext/ferro_std/load_library.c).
  private def windows_path(name)
    "#{@folder}/#{name}".tr("/", "\\")
  end

  def test_windows_loads_each_dll_in_the_folder_by_its_full_path
    write("std-0123456789abcdef.dll", "ferro_url_dylib.dll", "ferro_std.so", "ferro_time_features")

    assert_nil folders.add(@folder)
    assert_equal [windows_path("ferro_url_dylib.dll"), windows_path("std-0123456789abcdef.dll")], @loaded
  end

  def test_a_dll_windows_cannot_load_raises_load_error
    write("ferro_url_dylib.dll")

    error = assert_raises(LoadError) { folders(error: 126).add(@folder) }

    assert_equal "Windows can't load #{windows_path('ferro_url_dylib.dll')} (error 126)", error.message
  end

  def test_elsewhere_nothing_is_loaded
    write("ferro_url_dylib.dll")

    assert_nil folders(windows: false).add(@folder)
    assert_empty @loaded
  end

  # On a Ruby whose ABI a precompiled gem has no folder for, the gem's loader
  # is what says so, as Ruby requires the extension.
  def test_a_folder_that_does_not_exist_loads_nothing
    assert_nil folders.add(File.join(@folder, "4.2.0"))
    assert_empty @loaded
  end

  def test_a_nil_folder_loads_nothing
    assert_nil folders.add(nil)
    assert_empty @loaded
  end

  def test_a_folder_without_the_extension_that_loads_dlls_requires_nothing
    write("ferro_std.so")

    assert_nil DllFolders.require_load_library(@folder)
    assert_nil DllFolders.require_load_library(nil)
  end

  # File.join("", name) is a path in the root of the drive, where a file may
  # be. A test can't put one there, so its child answers that every path has a
  # file, and a require of any path it then asks about fails.
  def test_a_nil_folder_looks_for_no_extension
    _, errors, status = in_child(<<~RUBY)
      require "ferro/std"
      def File.file?(_path) = true
      Ferro::Std.const_get(:DllFolders).require_load_library(nil)
    RUBY

    assert_predicate status, :success?, errors
  end

  def test_only_windows_builds_have_the_extension_that_loads_dlls
    expected = Gem.win_platform? ? ["ferro_std_load_library.so"] : []

    assert_equal expected, Dir.glob("ferro_std_load_library.*", base: NATIVE)
  end

  # Windows has to load that extension before any of the gems' DLLs, so it can
  # import only what Windows and Ruby hold.
  def test_the_extension_that_loads_dlls_imports_no_dll_of_a_gem
    imports = Dir.glob("ferro_std_load_library.*", base: NATIVE).flat_map { |name| WindowsDll.read(File.join(NATIVE, name)).imports }

    assert_empty(imports.reject do |dll|
      dll.casecmp?(RbConfig::CONFIG["LIBRUBY_SO"]) || dll.downcase.start_with?("api-ms-win-") ||
        File.file?(File.join(ENV.fetch("SystemRoot"), "System32", dll))
    end)
  end

  def test_the_gem_loads_in_a_process_that_limits_its_dll_search
    printed, errors, status = in_child(%(#{LIMIT_DLL_SEARCH}require "ferro/std"; print Ferro::Std::VERSION))

    assert_predicate status, :success?, errors
    assert_equal Ferro::Std::VERSION, printed
  end

  def test_loading_the_gem_leaves_path_alone
    printed, errors, status = in_child(%(path = ENV["PATH"]; require "ferro/std"; print ENV["PATH"] == path))

    assert_predicate status, :success?, errors
    assert_equal "true", printed
  end

  # The gem's lib/ferro/std, holding +files+.
  private def own_folder(*files)
    dir = Dir.mktmpdir("ferro-std-own")
    files.each { |file| File.write(File.join(dir, file), "") }
    dir
  end

  def test_an_extension_loads_from_the_gems_own_folder
    own = own_folder("ferro_std.so")

    assert_equal own, DllFolders.native_folder(own, "ferro_std", nil, abi: "4.0.0", dlext: "so")
  ensure
    FileUtils.remove_entry(own)
  end

  def test_a_precompiled_gems_extension_loads_from_the_folder_of_its_ruby_abi
    own = own_folder("ferro_std.rb")

    assert_equal File.join(own, "4.0.0"), DllFolders.native_folder(own, "ferro_std", [:rb, File.join(own, "ferro_std.rb")], abi: "4.0.0", dlext: "so")
  ensure
    FileUtils.remove_entry(own)
  end

  # RubyGems keeps a gem's extension out of its lib where its
  # install_extension_in_lib setting is off, and loads it from the gem's
  # extension folder.
  def test_an_extension_out_of_the_gems_folder_loads_from_where_ruby_finds_it
    own = own_folder

    assert_equal "/gems/extensions/ferro/std", DllFolders.native_folder(own, "ferro_std", [:so, "/gems/extensions/ferro/std/ferro_std.so"], abi: "4.0.0", dlext: "so")
  ensure
    FileUtils.remove_entry(own)
  end

  def test_an_extension_ruby_cannot_find_has_no_folder
    own = own_folder

    assert_nil DllFolders.native_folder(own, "ferro_std", nil, abi: "4.0.0", dlext: "so")
  ensure
    FileUtils.remove_entry(own)
  end
end
