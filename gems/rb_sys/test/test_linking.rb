# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with rb-sys's shared library, which the gem
# carries beside it, rather than with a copy of rb-sys inside the
# extension, and with the shared library of std that ferro-std carries.
class TestLinking < Minitest::Test
  include RbSysSuite

  # A copy of the gem's lib folder in +into+, without rb-sys's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "rb_sys", RbSysSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and ferro-std from where it
  # is.
  private def loads_from(lib)
    in_child(%(require "ferro/rb_sys"; print Ferro::RbSys::VERSION), libs: [lib, LIBS.last],
      env: { "PATH" => RbSysSuite.path_without_native })
  end

  def test_the_gem_loads_with_rb_sys_beside_the_extension
    Dir.mktmpdir("ferro-rb_sys") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::RbSys::VERSION, printed
    end
  end

  def test_the_extension_needs_rb_sys_beside_it
    Dir.mktmpdir("ferro-rb_sys") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports std's shared library by name, which ferro-std
  # carries and the gem doesn't.
  def test_the_gem_carries_no_std
    refute(Dir.children(NATIVE).any? { |name| name.match?(/\A(?:lib)?std-\h+\./) })
  end
end
