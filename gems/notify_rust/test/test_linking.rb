# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# rustc links the extension with notify-rust's shared library, which the gem
# carries beside it, rather than with a copy of notify-rust inside the
# extension, and with the shared libraries of the gems it requires.
# notify-rust's library takes each crate it shares with another gem from the
# library of that crate's gem, and the gem carries none of those
# (gems/notify_rust/docs/contributors/design.md, "The crates it shares").
class TestLinking < Minitest::Test
  include NotifySuite

  # rb-sys's library has something to import only for a Ruby newer than
  # 4.0, where rb-sys compiles C versions of Ruby's inline functions, which
  # an older Ruby has in Rust, inlined into the crate that calls them
  # (gems/rb_sys/docs/contributors/design.md, "rb-sys's C fallbacks").
  RB_SYS_FALLBACKS = (Gem::Version.new(RUBY_VERSION[/\A\d+\.\d+/]) > Gem::Version.new("4.0")) ? %w[rb_sys] : []

  # The libraries that Linux's build of notify-rust's library imports from only where it is built
  # with zbus.
  ZBUS_LIBRARIES = ZBUS ? %w[crossbeam_utils proc_macro2 rustix serde_core] : []

  # The libraries that notify-rust's library records, by crate, of those
  # whose code it calls. macOS's linker records each library the code refers to. Linux's
  # and Windows' record one only for a symbol imported from it, and the other
  # crates there are macros, or generic or inline where they are called.
  RECORDED = case RbConfig::CONFIG["host_os"]
  when /darwin/
    %w[
      bitflags
      block2
      bytes
      cfg_if
      core_foundation_sys
      dispatch2
      libc
      log
      magnus
      num_traits
      objc2
      objc2_core_foundation
      objc2_foundation
      rb_sys
      time
    ]
  when /mingw/
    %w[magnus windows windows_core] + RB_SYS_FALLBACKS
  else
    %w[image magnus] + ZBUS_LIBRARIES + RB_SYS_FALLBACKS
  end.freeze

  # A copy of the gem's lib folder in +into+, without notify-rust's shared
  # library beside the extension where +without_dylib+.
  private def lib_copy(into, without_dylib:)
    FileUtils.cp_r(File.join(ROOT, "lib"), into)
    FileUtils.rm(File.join(into, "lib", "ferro", "notify_rust", NotifySuite.dylib)) if without_dylib
    File.join(into, "lib")
  end

  # Loads the gem in a child Ruby from +lib+, and the gems it needs from
  # where they are.
  private def loads_from(lib)
    includes = [lib, *LIBS.drop(1)].flat_map { |each| ["-I", each] }
    Open3.capture3(UNBUNDLED.merge("PATH" => NotifySuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: %(require "ferro/notify_rust"; print Ferro::NotifyRust::VERSION))
  end

  def test_the_gem_loads_with_notify_rust_beside_the_extension
    Dir.mktmpdir("ferro-notify_rust") do |dir|
      printed, errors, status = loads_from(lib_copy(dir, without_dylib: false))

      assert_predicate status, :success?, errors
      assert_equal Ferro::NotifyRust::VERSION, printed
    end
  end

  def test_the_extension_needs_notify_rust_beside_it
    Dir.mktmpdir("ferro-notify_rust") do |dir|
      _, errors, status = loads_from(lib_copy(dir, without_dylib: true))

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # ferro-image's library, under the name of notify-rust's, exports none of the
  # names the extension imports, as a library it wasn't built against lacks
  # some.
  def test_a_library_the_extension_was_not_built_against_is_a_load_error
    other = Dir.children(File.join(NotifySuite.dir_of("ferro/image"), "lib", "ferro", "image"))
      .find { |name| name.match?(/\A(?:lib)?ferro_image_dylib\./) }
    Dir.mktmpdir("ferro-notify_rust") do |dir|
      lib = lib_copy(dir, without_dylib: true)
      FileUtils.cp(File.join(NotifySuite.dir_of("ferro/image"), "lib", "ferro", "image", other),
        File.join(lib, "ferro", "notify_rust", NotifySuite.dylib))
      _, errors, status = loads_from(lib)

      refute_predicate status, :success?
      assert_match(/LoadError/, errors)
    end
  end

  # On Linux the extension's own name ends in .so, so it is left out by name.
  def test_the_gem_carries_no_library_but_notify_rusts
    carried = Dir.children(NATIVE).grep(/\.(?:so|dylib|dll)\z/).grep_v(/\Aferro_notify_rust\./)

    assert_equal [NotifySuite.dylib], carried
  end

  # A binary records each library it imports by its file name.
  private def recorded(binary)
    File.binread(binary).scan(/(?:lib)?ferro_(\w+)_dylib\.(?:so|dylib|dll)/).flatten.uniq
  end

  def test_notify_rusts_library_records_the_libraries_of_the_crates_it_calls
    assert_empty RECORDED - recorded(File.join(NATIVE, NotifySuite.dylib))
  end

  def test_the_extension_records_notify_rusts_library_and_magnuss
    extension = File.join(NATIVE, "ferro_notify_rust.#{RbConfig::CONFIG['DLEXT']}")

    assert_empty (%w[notify_rust magnus] + RB_SYS_FALLBACKS) - recorded(extension)
  end
end
