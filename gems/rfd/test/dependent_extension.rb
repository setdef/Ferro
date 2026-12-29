# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "fileutils"
require "open3"
require "tmpdir"
require File.join(File.dirname(RfdSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(RfdSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# The gem of test/fixtures/dependent, which stands for another Ferro gem: its
# extension, built in a workspace of its own against rfd's shared library
# with the features ferro-rfd records, and kept in a folder without that
# library (gems/rfd/docs/contributors/design.md, "A gem that uses
# ferro-rfd"). The tests that load it, in each kind's folder, share this one
# build of it.
module DependentExtension
  FIXTURE = File.join(RfdSuite::ROOT, "test", "fixtures", "dependent")

  # The Ruby files of the fixture's gem.
  RUBY = %w[ferro_rfd_dependent.rb through.rb].freeze

  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # The library crates a gem that uses ferro-rfd writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-rfd
  # requires carries one, but ferro-std; ferro-magnus carries the patched
  # magnus too, and ferro-raw_window_handle its core crate.
  LIBRARY_CRATES = RfdSuite::NEEDED_FEATURES.drop(1).zip(RfdSuite::LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(RfdSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(File.dirname(RfdSuite.lib_of("ferro/raw_window_handle")), "ext", "ferro_raw_window_handle_core") => "ext/ferro_raw_window_handle_core",
    File.join(RfdSuite::ROOT, "ext", "ferro_rfd_core") => "ext/ferro_rfd_core",
    File.join(RfdSuite::ROOT, "ext", "ferro_rfd_dylib") => "ext/ferro_rfd_dylib"
  ).freeze

  # The folder of the fixture's gem, built once for the whole process, which
  # is removed when the tests end.
  def self.folder
    @folder ||= build(Dir.mktmpdir("ferro-rfd-dependent"))
  end

  # The file the fixture's gem is required by, in +folder+.
  def self.loader(folder = self.folder)
    File.join(folder, "ferro_rfd_dependent.rb")
  end

  # The file that has ferro-rfd's methods run the fixture's.
  def self.through
    File.join(folder, "through.rb")
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as such a gem's extconf.rb builds its extension: with ferro-std's
  # toolchain, with std as a shared library in every crate, the dylibs among
  # them, and with the features the installed ferro-rfd records, which it
  # records in turn beside the extension. rb-sys's build script binds the
  # headers of this Ruby.
  def self.build(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    features = LibraryFeatures.installed("ferro-rfd", RfdSuite::ROOT)
    toolchain = FerroStdToolchain.of
    env = RfdSuite::UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, features, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    install(toolchain, features, dir)
  end
  private_class_method :build

  # Puts the extension the build left under +dir+ in a folder of its own,
  # with the record of +features+ and the gem's Ruby files.
  def self.install(toolchain, features, dir)
    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "gem").tap do |folder|
      FileUtils.mkdir_p(folder)
      FileUtils.cp(built, File.join(folder, "dependent.#{RbConfig::CONFIG['DLEXT']}"))
      RUBY.each { |file| FileUtils.cp(File.join(FIXTURE, file), folder) }
      features.write(folder)
    end
  end
  private_class_method :install

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+ with +features+, linked as extconf.rb links the gem's extension,
  # for the target it builds for. The crates come from Cargo's cache, where
  # the gem's own compile put them.
  def self.cargo_command(toolchain, features, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    options = features.names.flat_map { |feature| ["--features", feature] }
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *options, *target, "--", *toolchain.rustc_args]
  end
  private_class_method :cargo_command

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, rfd, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  folder
end
