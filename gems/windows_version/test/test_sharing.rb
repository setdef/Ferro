# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against
# windows-version's shared library and kept in a folder without it, loads once
# ferro-windows_version is loaded and fails without it: the system's loader gives
# it the copy ferro-windows_version put in the process
# (gems/windows_version/docs/contributors/design.md, "A gem that uses
# ferro-windows_version"). test/fixtures/dependent stands for that extension. Its
# Cargo.toml names windows-version on Windows alone, so everywhere else it builds
# without windows-version and loads whether or not ferro-windows_version is loaded.
class TestSharing < Minitest::Test
  include WindowsVersionSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-windows_version-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys and windows-version among them. rb-sys's build
  # script binds the headers of this Ruby. Answers the extension's path there.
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
    script = "#{requires}\nputs FerroWindowsVersionDependent::ANSWER"
    in_child(script, env: { "PATH" => WindowsVersionSuite.path_without_native })
  end

  # On Windows it asks for the version as it loads, with code it imports from
  # the shared library by name. It requires ferro/rb_sys as every gem that
  # uses the library does, since ferro-windows_version loads it where it
  # builds alone.
  def test_the_extension_runs_once_ferro_windows_version_is_loaded
    printed, errors, status = load_in_child("ferro/rb_sys", "ferro/windows_version", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_match BUILT ? /\A1\d\.\d+\.\d+\n\z/ : /\Ano windows-version\n\z/, printed
  end

  # ferro-rb_sys puts rb-sys and std in the process, and not windows-version.
  def test_only_a_windows_extension_needs_ferro_windows_version_loaded
    _, errors, status = load_in_child("ferro/rb_sys", TestSharing.extension)

    assert_equal !BUILT, status.success?, errors
    assert_equal BUILT, errors.include?("LoadError"), errors
  end

  # The extension names the library it imports by its file name, which is
  # ferro-windows_version's, and names it nowhere it doesn't use it.
  def test_only_a_windows_extension_imports_the_library_ferro_windows_version_carries
    assert_equal BUILT, File.binread(TestSharing.extension).include?(DYLIB)
  end
end
