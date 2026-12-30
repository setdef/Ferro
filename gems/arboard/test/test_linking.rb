# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"

# rustc links the extension with arboard's shared library, which the gem
# carries beside it, rather than with a copy of arboard inside the extension,
# and with the shared libraries of the gems it requires. arboard's library
# takes each crate it shares with another gem from the library of that crate's
# gem, and the gem carries none of those
# (gems/arboard/docs/contributors/design.md, "The crates").
class TestLinking < Minitest::Test
  include ClipboardSuite

  # The libraries that arboard's library records, by crate, of those whose
  # code it calls. macOS's linker records each library the code refers to.
  # Linux's and Windows' record one only for a symbol imported from it, and
  # the other crates there are macros, or generic or inline where they are
  # called.
  RECORDED = case RbConfig::CONFIG["host_os"]
  when /darwin/
    %w[
      bitflags
      block2
      bytes
      cfg_if
      dispatch2
      image
      libc
      magnus
      num_traits
      objc2
      objc2_app_kit
      objc2_core_foundation
      objc2_core_graphics
      objc2_foundation
      objc2_uniform_type_identifiers
      rb_sys
    ]
  when /mingw/
    %w[image log magnus]
  else
    %w[image log magnus parking_lot percent_encoding x11rb]
  end.freeze

  # rb-sys's library has something to import only for a Ruby newer than
  # 4.0, where rb-sys compiles C versions of Ruby's inline functions, which
  # an older Ruby has in Rust, inlined into the extension that calls them
  # (gems/rb_sys/docs/contributors/design.md, "rb-sys's C fallbacks").
  RB_SYS_FALLBACKS = (Gem::Version.new(RUBY_VERSION[/\A\d+\.\d+/]) > Gem::Version.new("4.0")) ? %w[rb_sys] : []

  # A copy of the gem's lib folder in +into+, without arboard's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "arboard", ClipboardSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => ClipboardSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/arboard"; print Ferro::Arboard::VERSION))
  end

  def test_the_gem_loads_with_arboard_beside_the_extension
    Dir.mktmpdir("ferro-arboard") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Arboard::VERSION, printed
    end
  end

  def test_the_extension_needs_arboard_beside_it
    Dir.mktmpdir("ferro-arboard") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # ferro-image's library, under the name of arboard's, exports none of the
  # names the extension imports, as a library it wasn't built against lacks
  # some.
  def test_a_library_the_extension_was_not_built_against_is_a_load_error
    other = Dir.children(File.join(ClipboardSuite.dir_of("ferro/image"), "lib", "ferro", "image"))
      .find { |name| name.match?(/\A(?:lib)?ferro_image_dylib\./) }
    Dir.mktmpdir("ferro-arboard") do |dir|
      lib = lib_copy(dir, without_dylib: true)
      FileUtils.cp(File.join(ClipboardSuite.dir_of("ferro/image"), "lib", "ferro", "image", other),
        File.join(lib, "ferro", "arboard", ClipboardSuite.dylib))
      _, errors, status = loads_from(lib)

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_arboards
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_arboard\./)

    assert_equal [ClipboardSuite.dylib], carried
  end

  # A binary records each library it imports by its file name.
  private def recorded(binary)
    File.binread(binary).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end

  def test_arboards_library_records_the_libraries_of_the_crates_it_calls
    assert_empty RECORDED - recorded(File.join(NATIVE, ClipboardSuite.dylib))
  end

  def test_the_extension_records_arboards_library_and_magnuss
    extension = File.join(NATIVE, "ferro_arboard.#{RbConfig::CONFIG['DLEXT']}")

    assert_empty (%w[arboard magnus] + RB_SYS_FALLBACKS) - recorded(extension)
  end
end
