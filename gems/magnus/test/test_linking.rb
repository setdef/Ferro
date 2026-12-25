# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# rustc links the extension with magnus's shared library, which the gem
# carries beside it, rather than with a copy of magnus inside the extension,
# and with the shared libraries of std, rb-sys, and bytes that ferro-std,
# ferro-rb_sys, and ferro-bytes carry.
class TestLinking < Minitest::Test
  include MagnusSuite

  # A copy of the gem's lib folder in +into+, without magnus's shared library
  # beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "magnus", MagnusSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/magnus"; print Ferro::Magnus::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => MagnusSuite.path_without_native })
  end

  def test_the_gem_loads_with_magnus_beside_the_extension
    Dir.mktmpdir("ferro-magnus") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Magnus::VERSION, printed
    end
  end

  def test_the_extension_needs_magnus_beside_it
    Dir.mktmpdir("ferro-magnus") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension and magnus's library import the shared libraries of std,
  # rb-sys, and bytes by name, which ferro-std, ferro-rb_sys, and ferro-bytes
  # carry and the gem doesn't.
  def test_the_gem_carries_no_std_rb_sys_or_bytes
    refute(Dir.children(NATIVE).any? { |name| name.match?(/\A(?:lib)?(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib)\./) })
  end
end
