# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

return unless RbConfig::CONFIG["host_os"].match?(/linux|mingw|mswin/)

require "test_helper"

# rustc links the extension with parking_lot's shared library, which the gem
# carries beside it, and with the shared libraries of magnus, bytes, rb-sys,
# and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry
# (gems/parking_lot/docs/contributors/design.md, "Where the library is
# found").
class TestLinking < Minitest::Test
  include ParkingLotSuite

  # A copy of the gem's lib folder in +into+, without parking_lot's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "parking_lot", DYLIB)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/parking_lot"; print Ferro::ParkingLot::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => ParkingLotSuite.path_without_native })
  end

  def test_the_gem_loads_with_parking_lot_beside_the_extension
    Dir.mktmpdir("ferro-parking_lot") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::ParkingLot::VERSION, printed
    end
  end

  def test_the_extension_needs_the_library_beside_it
    Dir.mktmpdir("ferro-parking_lot") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # Windows finds the DLL only in a folder added to its DLL search, which
  # ferro-std's DllFolders does. On Linux its add takes the folder and does
  # nothing with it.
  def test_loading_the_gem_adds_its_extension_s_folder_to_the_dll_search
    script = <<~SCRIPT
      require "ferro/std"
      require "ferro/smallvec"
      added = []
      record = Module.new { define_method(:add) { |folder| added << folder; super(folder) } }
      Ferro::Std.const_get(:DllFolders).prepend(record)
      require "ferro/parking_lot"
      puts added.map { |folder| File.basename(folder) }
    SCRIPT

    printed, errors, status = in_child(script)

    assert_predicate status, :success?, errors
    assert_includes printed.lines(chomp: true), "parking_lot"
  end

  def test_the_extension_imports_the_library_the_gem_carries
    assert_includes File.binread(extension), DYLIB
  end

  # The extension imports the shared libraries of std, rb-sys, bytes, and
  # magnus by name, which ferro-std, ferro-rb_sys, ferro-bytes, and
  # ferro-magnus carry and the gem doesn't, and parking_lot's library those
  # of cfg-if, smallvec, libc, and windows-link, which their gems carry.
  def test_the_gem_carries_no_other_gem_s_library
    others = /\A(?:lib)?(?:std-\h+|ferro_(?:rb_sys|bytes|magnus|cfg_if|smallvec|libc|windows_link)_dylib)\./

    refute(Dir.children(NATIVE).any? { |name| name.match?(others) })
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/parking_lot/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dll)/, File.binread(extension))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_parking_lot.") }
  end
end
