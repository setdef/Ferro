# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with regex's shared library, which
# the gem carries beside it, rather than with a copy of regex
# inside the extension, and with the shared libraries of magnus, bytes,
# rb-sys, and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry.
class TestLinking < Minitest::Test
  include RegexSuite

  # A copy of the gem's lib folder in +into+, without regex's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "regex", RegexSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/regex"; print Ferro::Regex::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => RegexSuite.path_without_native })
  end

  def test_the_gem_loads_with_regex_beside_the_extension
    Dir.mktmpdir("ferro-regex") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Regex::VERSION, printed
    end
  end

  def test_the_extension_needs_regex_beside_it
    Dir.mktmpdir("ferro-regex") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The library of regex takes memchr from ferro-memchr's library rather than
  # holding a copy, so it imports that library by its file name
  # (gems/regex/docs/contributors/design.md, "What the library holds").
  def test_the_library_of_regex_imports_the_library_of_memchr_ferro_memchr_carries
    library = File.binread(File.join(NATIVE, RegexSuite.dylib))

    assert_match(/(?:lib)?ferro_memchr_dylib\.(?:so|dylib|dll)/, library)
  end

  # The gem imports the shared libraries of std, rb-sys, bytes, magnus, and
  # memchr by name, which ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus,
  # and ferro-memchr carry and the gem doesn't.
  def test_the_gem_carries_no_std_rb_sys_bytes_magnus_or_memchr
    refute(Dir.children(NATIVE).any? do |name|
      name.match?(/\A(?:lib)?(?:std-\h+|ferro_rb_sys_dylib|ferro_bytes_dylib|ferro_magnus_dylib|ferro_memchr_dylib)\./)
    end)
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/regex/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_regex.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
