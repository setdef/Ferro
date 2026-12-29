# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with image's shared library, which
# the gem carries beside it, rather than with a copy of image
# inside the extension, and with the shared libraries of magnus, bytes,
# rb-sys, and std that ferro-magnus, ferro-bytes, ferro-rb_sys, and
# ferro-std carry.
class TestLinking < Minitest::Test
  include ImageSuite

  # A copy of the gem's lib folder in +into+, without image's
  # shared library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "image", ImageSuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    in_child(%(require "ferro/image"; print Ferro::Image::VERSION), libs: [lib, *LIBS.drop(1)],
      env: { "PATH" => ImageSuite.path_without_native })
  end

  def test_the_gem_loads_with_image_beside_the_extension
    Dir.mktmpdir("ferro-image") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::Image::VERSION, printed
    end
  end

  def test_the_extension_needs_image_beside_it
    Dir.mktmpdir("ferro-image") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # The extension and image's library import the shared libraries of std,
  # rb-sys, bytes, magnus, and each crate below image that has a gem, which
  # those gems carry and this one doesn't.
  def test_the_gem_carries_no_library_but_image_s
    assert_equal [ImageSuite.dylib], Dir.children(NATIVE).grep(/\A(?:lib)?(?:std-\h+|ferro_\w+_dylib)\./)
  end

  # image's library is built without image's avif feature, so it holds no
  # AV1 encoder (gems/image/docs/contributors/design.md, "image's
  # features"). The library keeps its symbols, which name each crate in it.
  def test_image_s_library_holds_no_av1_encoder
    library = File.binread(File.join(NATIVE, ImageSuite.dylib))

    assert_includes library, "png"
    assert_equal 0, library.scan("rav1e").size, "rav1e is in image's library"
  end

  # The extension reaches Ruby through magnus, whose code it imports from
  # ferro-magnus's library, by that library's file name
  # (gems/image/docs/contributors/design.md, "Reaching Ruby").
  def test_the_extension_imports_the_library_of_magnus_ferro_magnus_carries
    extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_image.") }

    assert_match(/(?:lib)?ferro_magnus_dylib\.(?:so|dylib|dll)/, File.binread(extension))
  end
end
