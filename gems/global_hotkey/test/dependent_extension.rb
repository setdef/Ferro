# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "fileutils"
require "open3"
require "tmpdir"
require File.join(File.dirname(HotkeySuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(HotkeySuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# The extension of test/fixtures/dependent, which stands for another Ferro
# gem's: built in a workspace of its own against global-hotkey's shared
# library, and kept in a folder without it
# (gems/global_hotkey/docs/contributors/design.md, "A gem that uses
# ferro-global_hotkey"). The tests that load it, in each kind's folder, share
# this one build of it.
module DependentExtension
  FIXTURE = File.join(HotkeySuite::ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-global_hotkey writes into its
  # folder, as its extconf.rb writes them, each from the gem that carries it:
  # the crate's folder there, and the folder it goes to. Every gem
  # ferro-global_hotkey requires carries one, but ferro-std, and ferro-magnus
  # carries the patched magnus too.
  LIBRARY_CRATES = HotkeySuite::NEEDED_FEATURES.drop(1).zip(HotkeySuite::LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(HotkeySuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(HotkeySuite::ROOT, "ext", "ferro_global_hotkey_dylib") => "ext/ferro_global_hotkey_dylib",
    File.join(HotkeySuite::ROOT, "ext", "ferro_global_hotkey_core") => "ext/ferro_global_hotkey_core"
  ).freeze

  # The extension's path, built once for the whole process into a folder of
  # its own, which is removed when the tests end.
  def self.path
    @path ||= build(Dir.mktmpdir("ferro-global_hotkey-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as extconf.rb builds the gem's extension: with ferro-std's
  # toolchain, and with std as a shared library in every crate, the dylibs
  # among them. rb-sys's build script binds the headers of this Ruby.
  # Answers the extension's path there.
  def self.build(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    toolchain = FerroStdToolchain.of
    env = HotkeySuite::UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "ext", "dependent.#{RbConfig::CONFIG['DLEXT']}").tap do |extension|
      FileUtils.mkdir_p(File.dirname(extension))
      FileUtils.cp(built, extension)
    end
  end
  private_class_method :build

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+, linked as extconf.rb links the gem's extension, for the target it
  # builds for. The crates come from Cargo's cache, where the gem's own
  # compile put them.
  def self.cargo_command(toolchain, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *target, "--", *toolchain.rustc_args]
  end
  private_class_method :cargo_command

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, global-hotkey, and the crates below them, which can take longer
  # than the test watchdog gives one test.
  path
end
