# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against the
# shared libraries of icu_locale_core and the crates it uses, and kept in a
# folder without them, loads once ferro-icu_locale_core is loaded and fails
# without it: the system's loader gives it the copy of icu_locale_core that
# ferro-icu_locale_core put in the process, and it has that copy write a
# message (gems/icu_locale_core/docs/contributors/design.md, "A gem that uses
# ferro-icu_locale_core"). test/fixtures/dependent stands for that extension.
class TestSharing < Minitest::Test
  include IcuLocaleCoreSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-icu_locale_core-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys, icu_locale_core, and the crates it uses among
  # them. rb-sys's build script binds the headers of this Ruby. Answers the
  # extension's path there.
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
    script = "#{requires}\nprint FerroIcuLocaleCoreDependent::LENGTH"
    in_child(script, env: { "PATH" => IcuLocaleCoreSuite.path_without_native })
  end

  # It asks icu_locale_core for a Language of "x2" as it loads, and keeps the
  # length of the ParseError's message, which icu_locale_core's library writes.
  def test_the_extension_runs_on_icu_locale_core_once_ferro_icu_locale_core_is_loaded
    printed, errors, status = load_in_child("ferro/icu_locale_core", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "The given language subtag is invalid".bytesize.to_s, printed
  end

  # The gems of the crates icu_locale_core uses put their crates, std, and
  # rb-sys in the process, and not icu_locale_core.
  def test_the_extension_without_ferro_icu_locale_core_finds_no_icu_locale_core
    features = %w[ferro/zerovec ferro/tinystr ferro/litemap ferro/writeable]
    _, errors, status = load_in_child(*features, TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-icu_locale_core's.
  def test_the_extension_imports_the_library_ferro_icu_locale_core_carries
    assert_includes File.binread(TestSharing.extension), IcuLocaleCoreSuite.dylib
  end
end
