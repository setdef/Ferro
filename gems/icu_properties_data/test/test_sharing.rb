# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against
# icu_properties_data's shared library and kept in a folder without it, loads
# once ferro-icu_properties_data is loaded. Where the linker records the
# library though the extension imports nothing from it, the extension takes
# the copy ferro-icu_properties_data put in the process, and fails without it
# (gems/icu_properties_data/docs/contributors/design.md, "A gem that uses
# ferro-icu_properties_data"). test/fixtures/dependent stands for that
# extension.
class TestSharing < Minitest::Test
  include IcuPropertiesDataSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-icu_properties_data-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys and icu_properties_data
  # among them. rb-sys's build script
  # binds the headers of this Ruby. Answers the extension's path there.
  def self.build_extension(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    toolchain = FerroStdToolchain.of
    env = UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "ext", "dependent.#{RbConfig::CONFIG['DLEXT']}").tap do |extension|
      FileUtils.mkdir_p(File.dirname(extension))
      FileUtils.cp(built, extension)
    end
  end

  # The Cargo command that builds the fixture into +dir+, linked as
  # extconf.rb links the gem's extension, for the target it builds for. The
  # crates come from Cargo's cache, where the gem's own compile put them.
  def self.cargo_command(toolchain, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(FIXTURE, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *target, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys
  # and its build script's crates, which can take longer than the test
  # watchdog gives one test.
  extension

  private def load_in_child(*features)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    in_child("#{requires}\nprint FerroIcuPropertiesDataDependent::UNICODE_VERSION")
  end

  # It takes the Unicode version of the crate's data from a macro of
  # icu_properties_data, as it compiles, and keeps the version.
  def test_the_extension_runs_once_ferro_icu_properties_data_is_loaded
    printed, errors, status = load_in_child("ferro/icu_properties_data", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "18.0.0", printed
  end

  # ferro-magnus puts magnus, bytes, rb-sys, and std in the process, and not
  # icu_properties_data's library.
  def test_the_extension_needs_ferro_icu_properties_data_only_where_the_linker_records_its_library
    _, errors, status = load_in_child("ferro/magnus", TestSharing.extension)

    assert_equal !RECORDS_UNUSED_LIBRARY, status.success?, errors
    assert_equal RECORDS_UNUSED_LIBRARY, errors.include?("LoadError"), errors
  end

  def test_the_extension_records_the_library_ferro_icu_properties_data_carries_where_the_linker_does
    assert_equal RECORDS_UNUSED_LIBRARY, File.binread(TestSharing.extension).include?(IcuPropertiesDataSuite.dylib)
  end
end
