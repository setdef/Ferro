# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"

# Another Ferro gem's extension, built in a workspace of its own against the
# shared libraries of zerotrie and the crates below it and kept in a folder
# without them, loads once ferro-zerotrie is loaded and
# fails without it: the system's loader gives it the copy of zerotrie that
# ferro-zerotrie put in the process, and it runs zerotrie's code there
# (gems/zerotrie/docs/contributors/design.md, "A gem that uses
# ferro-zerotrie"). test/fixtures/dependent stands for that extension.
class TestSharing < Minitest::Test
  include ZerotrieSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-zerotrie-dependent"))
  end

  # Builds the fixture in +dir+ as extconf.rb builds the gem's extension:
  # with ferro-std's toolchain, and with std as a shared library in every
  # crate, the dylibs of rb-sys, zerotrie, and the crates below it among
  # them. rb-sys's build script binds the headers of this Ruby.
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
    script = "#{requires}\nprint FerroZerotrieDependent::LENGTH"
    in_child(script, env: { "PATH" => ZerotrieSuite.path_without_native })
  end

  # It measures the text of one of zerotrie's errors as it loads, through the
  # Display that only the library holds.
  def test_the_extension_runs_on_zerotrie_once_ferro_zerotrie_is_loaded
    printed, errors, status = load_in_child("ferro/zerotrie", TestSharing.extension)

    assert_predicate status, :success?, errors
    assert_equal "Mixed-case data added to case-insensitive trie".length.to_s, printed
  end

  # ferro-zerovec and ferro-litemap put rb-sys, std, and every crate below
  # zerotrie in the process, and not zerotrie.
  def test_the_extension_without_ferro_zerotrie_finds_no_zerotrie
    _, errors, status = load_in_child("ferro/zerovec", "ferro/litemap", TestSharing.extension)

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-zerotrie's.
  def test_the_extension_imports_the_library_ferro_zerotrie_carries
    assert_includes File.binread(TestSharing.extension), ZerotrieSuite.dylib
  end
end
