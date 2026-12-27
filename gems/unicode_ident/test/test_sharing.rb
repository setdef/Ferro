# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: (MIT OR Apache-2.0) AND Unicode-3.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against
# unicode_ident's shared library and kept in a folder without it, loads
# once ferro-unicode_ident is loaded and fails without it: the system's
# loader gives it the copy ferro-unicode_ident put in the process, and
# it calls unicode_ident's code there
# (gems/unicode_ident/docs/contributors/design.md, "A gem that uses
# ferro-unicode_ident"). test/fixtures/dependent stands for that
# extension.
class TestSharing < Minitest::Test
  include UnicodeIdentSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-unicode_ident-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys and unicode_ident among them. rb-sys's build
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
    script = "#{requires}\nprint FerroUnicodeIdentDependent::ANSWERS"
    in_child(script, env: { "PATH" => UnicodeIdentSuite.path_without_native })
  end

  # It asks unicode-ident, as it loads, whether "a" and "1" can start an
  # identifier and whether "1" can continue one, with code it imports from the
  # shared library by name, and keeps the answers.
  def test_the_extension_runs_on_unicode_ident_once_ferro_unicode_ident_is_loaded
    printed, errors, status = load_in_child("ferro/unicode_ident", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "true false true", printed
  end

  # ferro-rb_sys puts rb-sys and std in the process, and not
  # unicode_ident.
  def test_the_extension_without_ferro_unicode_ident_finds_no_unicode_ident
    _, errors, status = load_in_child("ferro/rb_sys", TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-unicode_ident's.
  def test_the_extension_imports_the_library_ferro_unicode_ident_carries
    assert_includes File.binread(TestSharing.extension), UnicodeIdentSuite.dylib
  end
end
