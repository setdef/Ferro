# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# rustc links the extension with urlpattern's shared library, which the gem
# carries beside it, rather than with a copy of urlpattern inside the extension,
# and with the shared libraries of the gems it requires, which those gems
# carry (gems/urlpattern/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include UrlpatternSuite

  # A copy of the gem's lib folder in +into+, without urlpattern's shared library
  # beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "urlpattern", UrlpatternSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => UrlpatternSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/urlpattern"; print Ferro::Urlpattern::VERSION))
  end

  def test_the_gem_loads_with_urlpattern_beside_the_extension
    Dir.mktmpdir("ferro-urlpattern") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Urlpattern::VERSION, printed
    end
  end

  def test_the_extension_needs_urlpattern_beside_it
    Dir.mktmpdir("ferro-urlpattern") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension imports the shared libraries of std and of each crate
  # another gem holds by name, from the gems that carry them, and the gem
  # carries none of them. On Linux the extension's own name ends in .so,
  # so it is left out by name.
  def test_the_gem_carries_no_library_but_urlpatterns
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_urlpattern\./)

    assert_equal [UrlpatternSuite.dylib], carried
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name.
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_urlpattern.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
