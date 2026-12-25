# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against the
# shared library of potential_utf and those below it, and kept in a folder
# without them, loads once ferro-potential_utf is loaded and fails without
# it: the system's loader gives it the copy of potential_utf that
# ferro-potential_utf put in the process, and it has that copy write a text
# (gems/potential_utf/docs/contributors/design.md, "A gem that uses
# ferro-potential_utf"). test/fixtures/dependent stands for that extension.
class TestSharing < Minitest::Test
  include PotentialUtfSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-potential_utf-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys, potential_utf, zerovec,
  # writeable, yoke, zerofrom, and stable_deref_trait among them. rb-sys's build script binds the headers of this Ruby.
  # Answers the extension's path there.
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
    script = "#{requires}\nprint FerroPotentialUtfDependent::DEBUG"
    in_child(script, env: { "PATH" => PotentialUtfSuite.path_without_native })
  end

  # It formats bytes that aren't UTF-8, as a PotentialUtf8, for Debug as it
  # loads, and keeps the text, which potential_utf's library writes.
  def test_the_extension_runs_on_potential_utf_once_ferro_potential_utf_is_loaded
    printed, errors, status = load_in_child("ferro/potential_utf", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "[102, 255]", printed
  end

  # ferro-zerovec, ferro-writeable, and the gems they load put rb-sys, std,
  # zerovec, writeable, and those below them in the process, and not
  # potential_utf.
  def test_the_extension_without_ferro_potential_utf_finds_no_potential_utf
    _, errors, status = load_in_child("ferro/zerovec", "ferro/writeable", TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-potential_utf's.
  def test_the_extension_imports_the_library_ferro_potential_utf_carries
    assert_includes File.binread(TestSharing.extension), PotentialUtfSuite.dylib
  end
end
