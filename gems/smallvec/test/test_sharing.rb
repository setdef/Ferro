# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against
# smallvec's shared library and kept in a folder without it, loads
# once ferro-smallvec is loaded and fails without it: the system's
# loader gives it the copy ferro-smallvec put in the process, and
# it calls smallvec's code there
# (gems/smallvec/docs/contributors/design.md, "A gem that uses
# ferro-smallvec"). test/fixtures/dependent stands for that
# extension.
class TestSharing < Minitest::Test
  include SmallvecSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-smallvec-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys and smallvec among them. rb-sys's build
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
    script = "#{requires}\nprint FerroSmallvecDependent::ANSWERS"
    in_child(script, env: { "PATH" => SmallvecSuite.path_without_native })
  end

  # As it loads, it fills a SmallVec that holds two bytes with three, and
  # prints one of smallvec's errors with code it imports from the shared
  # library by name, and keeps the answers.
  def test_the_extension_runs_on_smallvec_once_ferro_smallvec_is_loaded
    printed, errors, status = load_in_child("ferro/smallvec", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "true Allocation error: CapacityOverflow", printed
  end

  # ferro-rb_sys puts rb-sys and std in the process, and not
  # smallvec.
  def test_the_extension_without_ferro_smallvec_finds_no_smallvec
    _, errors, status = load_in_child("ferro/rb_sys", TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-smallvec's.
  def test_the_extension_imports_the_library_ferro_smallvec_carries
    assert_includes File.binread(TestSharing.extension), SmallvecSuite.dylib
  end
end
