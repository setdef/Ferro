# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require File.join(File.dirname(MagnusSuite::LIBS[2]), "ext", "ferro_rb_sys", "library_crate")

# Another Ferro gem's extension, built in a workspace of its own against
# magnus's shared library and kept in a folder without it, loads once
# ferro-magnus is loaded and fails without it: the system's loader gives it
# the copy ferro-magnus put in the process, and it calls magnus's code there
# (gems/magnus/docs/contributors/design.md, "A gem that uses ferro-magnus").
# test/fixtures/dependent stands for that extension.
class TestSharing < Minitest::Test
  include MagnusSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-magnus writes into its
  # vendor/, as its extconf.rb writes them, each from the gem that carries
  # it: the crate's folder there, and the folder it goes to.
  LIBRARY_CRATES = {
    File.join(File.dirname(LIBS[2]), "ext", "ferro_rb_sys_dylib") => "vendor/ferro_rb_sys_dylib",
    File.join(File.dirname(LIBS[1]), "ext", "ferro_bytes_dylib") => "vendor/ferro_bytes_dylib",
    File.join(ROOT, "ext", "ferro_magnus_dylib") => "vendor/ferro_magnus_dylib",
    File.join(ROOT, "vendor", "magnus_magnus") => "vendor/magnus_magnus",
  }.freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-magnus-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in its vendor/,
  # and builds it there as extconf.rb builds the gem's extension: with
  # ferro-std's toolchain, and with std as a shared library in every crate,
  # the dylibs of rb-sys, bytes, and magnus among them. rb-sys's build
  # script binds the headers of this Ruby. Answers the extension's path
  # there.
  def self.build_extension(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    toolchain = FerroStdToolchain.of
    env = UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "ext", "dependent.#{RbConfig::CONFIG['DLEXT']}").tap do |extension|
      FileUtils.mkdir_p(File.dirname(extension))
      FileUtils.cp(built, extension)
    end
  end

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+, linked as extconf.rb links the gem's extension, for the target it
  # builds for. The crates come from Cargo's cache, where the gem's own
  # compile put them.
  def self.cargo_command(toolchain, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *target, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, and their build scripts' crates, which can take longer than the
  # test watchdog gives one test.
  extension

  private def load_in_child(*features)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    script = "#{requires}\nprint FerroMagnusDependent::GREETING"
    in_child(script, env: { "PATH" => MagnusSuite.path_without_native })
  end

  # It defines a module and a constant with magnus's code, which it imports
  # from the shared library by name.
  def test_the_extension_runs_on_magnus_once_ferro_magnus_is_loaded
    printed, errors, status = load_in_child("ferro/magnus", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "shared", printed
  end

  # ferro-bytes puts std, rb-sys, and bytes in the process, and not magnus.
  def test_the_extension_without_ferro_magnus_finds_no_magnus
    _, errors, status = load_in_child("ferro/bytes", TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-magnus's.
  def test_the_extension_imports_the_library_ferro_magnus_carries
    assert_includes File.binread(TestSharing.extension), MagnusSuite.dylib
  end
end
