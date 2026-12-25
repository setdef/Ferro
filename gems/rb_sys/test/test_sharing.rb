# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against
# rb-sys's shared library and kept in a folder without it, loads once
# ferro-rb_sys is loaded and fails without it: the system's loader gives it
# the copy ferro-rb_sys put in the process, and it calls rb-sys's Rust code
# and C fallbacks there (gems/rb_sys/docs/contributors/design.md, "A gem
# that uses ferro-rb_sys"). test/fixtures/dependent stands for that
# extension.
class TestSharing < Minitest::Test
  include RbSysSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder
  # of its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-rb_sys-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, rb-sys's dylib among them. rb-sys's build script binds the
  # headers of this Ruby. Answers the extension's path there.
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
    script = "#{requires}\nprint FerroRbSysDependent::LENGTH, ' ', FerroRbSysDependent::MEMSIZE_DELTA"
    in_child(script, env: { "PATH" => RbSysSuite.path_without_native })
  end

  # It calls rb-sys's stable API, whose C fallback, on a Ruby newer than
  # rb-sys's Rust implementations, only the shared library exports, and
  # rb-sys's own Rust code, which it imports by names that Cargo's hash of
  # rb-sys's build makes.
  def test_the_extension_runs_on_rb_sys_once_ferro_rb_sys_is_loaded
    printed, errors, status = load_in_child("ferro/rb_sys", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "6 0", printed
  end

  def test_the_extension_alone_finds_no_rb_sys
    _, errors, status = load_in_child("ferro/std", TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-rb_sys's.
  def test_the_extension_imports_the_library_ferro_rb_sys_carries
    assert_includes File.binread(TestSharing.extension), RbSysSuite.dylib
  end
end
