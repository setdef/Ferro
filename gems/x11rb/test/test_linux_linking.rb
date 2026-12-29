# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

return unless RbConfig::CONFIG["host_os"].match?(/linux/)

require "test_helper"

# rustc links the extension with x11rb's shared library, which the gem
# carries beside it, rather than with a copy of x11rb inside the extension,
# and with the shared libraries of magnus, bytes, rb-sys, and std that
# ferro-magnus, ferro-bytes, ferro-rb_sys, and ferro-std carry.
class TestLinuxLinking < Minitest::Test
  include X11rbSuite

  # A copy of the gem's lib folder in +into+, without x11rb's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "x11rb", DYLIB)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/x11rb"; print Ferro::X11rb::VERSION), libs: [lib, *LIBS.drop(1)])
  end

  def test_the_gem_loads_with_x11rb_beside_the_extension
    Dir.mktmpdir("ferro-x11rb") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::X11rb::VERSION, printed
    end
  end

  def test_the_extension_needs_x11rb_beside_it
    Dir.mktmpdir("ferro-x11rb") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports the shared libraries of std, rb-sys, bytes, and
  # magnus by name, which ferro-std, ferro-rb_sys, ferro-bytes, and
  # ferro-magnus carry and the gem doesn't.
  def test_the_gem_carries_no_std_rb_sys_bytes_or_magnus
    refute(Dir.children(NATIVE).any? do |name|
      name.match?(/\Alib(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib|ferro_magnus_dylib)\./)
    end)
  end

  # ferro-bitflags and ferro-rustix carry the shared libraries of bitflags and
  # rustix, which the gem doesn't.
  def test_the_gem_carries_no_bitflags_or_rustix
    refute(Dir.children(NATIVE).any? { |name| name.match?(/\Alibferro_(?:bitflags|rustix)_dylib\./) })
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/x11rb/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    assert_match(/libferro_magnus_dylib\.(?:so|dylib)/, File.binread(extension))
  end

  private def extension
    $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_x11rb.") }
  end
end
