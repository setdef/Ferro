# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Another Ferro gem's extension, linked with std's shared library as this
# gem's is and kept in a folder without it, loads once ferro-std is loaded
# and fails without it: the system's loader gives it the copy ferro-std put
# in the process (gems/std/docs/contributors/design.md, "A gem that uses
# ferro-std"). test/fixtures/dependent stands for that extension.
class TestSharing < Minitest::Test
  include StdSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder
  # of its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-std-dependent", scratch))
  end

  # Where the fixture builds: /dev/shm, which is memory, and elsewhere the
  # system's temporary folder. The pre-push hook's compiles saturate the
  # disk, where Cargo's new home and target folder then wait past the test
  # watchdog's limit (docs/contributors/design/gate.md, "Tests under the
  # hook's load"). Some systems mount /dev/shm without permission to run
  # what is in it, which the trial script finds out.
  def self.scratch
    Dir.mktmpdir("ferro-std-trial", "/dev/shm") do |trial|
      script = File.join(trial, "trial")
      File.write(script, "#!/bin/sh\n")
      File.chmod(0o755, script)
      "/dev/shm" if system(script)
    end || Dir.tmpdir
  rescue SystemCallError
    Dir.tmpdir
  end

  # Builds the fixture with the toolchain extconf.rb builds the gem with,
  # in +dir+, and answers the extension's path there. Cargo runs in a
  # CARGO_HOME of its own, since the fixture needs no registry and another
  # Cargo process of the gate may hold the shared home's lock
  # (docs/contributors/design/gate.md, "Tests under the hook's load").
  def self.build_extension(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    toolchain = FerroStdToolchain.of
    env = { "CARGO_HOME" => File.join(dir, "cargo-home"), "FERRO_STD_RUBY_ABI" => ruby_abi }
    output, status = Open3.capture2e(env, *cargo_command(toolchain, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "ext", "dependent.#{RbConfig::CONFIG['DLEXT']}").tap do |extension|
      FileUtils.mkdir_p(File.dirname(extension))
      FileUtils.cp(built, extension)
    end
  end

  # The Cargo command that builds the fixture into +dir+, linked as
  # extconf.rb links the gem's extension, for the target it builds for.
  def self.cargo_command(toolchain, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(FIXTURE, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *target, "--", *toolchain.rustc_args]
  end

  # The ABI version a Ruby that is not a release checks an extension for:
  # the number after the + of its ruby_version, as in 4.1.0+5, and 0 for a
  # release, which checks none.
  def self.ruby_abi
    RbConfig::CONFIG["ruby_version"][/\+(\d+)\z/, 1] || "0"
  end

  private def load_in_child(*features)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    in_child("#{requires}\nprint :loaded", env: { "PATH" => StdSuite.path_without_native })
  end

  def test_the_extension_loads_once_ferro_std_is_loaded
    printed, errors, status = load_in_child("ferro/std", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "loaded", printed
  end

  def test_the_extension_alone_finds_no_std
    _, errors, status = load_in_child(TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-std's, since one rustc built both for one target.
  def test_the_extension_imports_the_library_ferro_std_carries
    assert_includes File.binread(TestSharing.extension), StdSuite.std_library
  end
end
