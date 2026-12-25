# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require File.join(File.dirname(StableDerefTraitSuite::LIBS[3]), "ext", "ferro_rb_sys", "library_crate")

# Another Ferro gem's build, in a workspace of its own: two shared
# libraries that use stable_deref_trait, and an extension that uses both
# and the crate. rustc builds it only because each takes the crate from
# ferro-stable_deref_trait's library: it refuses two shared libraries that
# each contain a third crate
# (gems/stable_deref_trait/docs/contributors/design.md, "A gem that uses
# ferro-stable_deref_trait"). test/fixtures/dependent stands for that gem.
class TestSharing < Minitest::Test
  include StableDerefTraitSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-stable_deref_trait writes into
  # its folder, as its extconf.rb writes them, each from the gem that
  # carries it: the crate's folder there, and the folder it goes to.
  LIBRARY_CRATES = {
    File.join(File.dirname(LIBS[3]), "ext", "ferro_rb_sys_dylib") => "vendor/ferro_rb_sys_dylib",
    File.join(File.dirname(LIBS[2]), "ext", "ferro_bytes_dylib") => "vendor/ferro_bytes_dylib",
    File.join(File.dirname(LIBS[1]), "ext", "ferro_magnus_dylib") => "vendor/ferro_magnus_dylib",
    File.join(File.dirname(LIBS[1]), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_stable_deref_trait_dylib") => "vendor/ferro_stable_deref_trait_dylib",
  }.freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-stable_deref_trait-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as extconf.rb builds the gem's extension: with ferro-std's
  # toolchain, and with std as a shared library in every crate. rb-sys's
  # build script binds the headers of this Ruby. Answers the extension's
  # path there.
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
    built = ["--package", "dependent", "--lib", *paths, *target]
    ["cargo", "rustc", "--release", "--offline", "--locked", *built, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, and their build scripts' crates, which can take longer than the
  # test watchdog gives one test.
  extension

  # Runs a child Ruby that requires each of +features+ first, and prints
  # what the fixture's extension worked out as it loaded.
  private def load_in_child(*features)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    in_child("#{requires}\nprint FerroStableDerefTraitDependent::SUM")
  end

  # The extension adds up a byte behind each of the two libraries' types,
  # which implement StableDeref, and one behind an Arc, whose impls of the
  # crate's traits come with the features the library builds the crate with,
  # which the fixture doesn't ask for.
  def test_the_extension_runs_once_ferro_stable_deref_trait_is_loaded
    printed, errors, status = load_in_child("ferro/stable_deref_trait", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "6", printed
  end

  # ferro-magnus puts std, rb-sys, bytes, and magnus in the process, and
  # not stable_deref_trait.
  def test_the_extension_needs_ferro_stable_deref_trait_where_the_linker_records_it
    _, errors, status = load_in_child("ferro/magnus", TestSharing.extension)

    assert_equal !RECORDS_LIBRARY, status.success?, errors
    assert_equal RECORDS_LIBRARY, errors.include?("LoadError"), errors
  end

  def test_the_extension_names_the_library_where_the_linker_records_it
    assert_equal RECORDS_LIBRARY, File.binread(TestSharing.extension).include?(StableDerefTraitSuite.dylib)
  end
end
