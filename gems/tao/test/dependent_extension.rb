# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "fileutils"
require "open3"
require "tmpdir"
require File.join(File.dirname(TaoSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(TaoSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# The gem of test/fixtures/dependent, which stands for another Ferro gem: its
# extension, built in a workspace of its own against tao's shared library, and
# kept in a folder without that library (gems/tao/docs/contributors/design.md, "A gem that uses
# ferro-tao"). The tests that load it, in each kind's folder, share this one
# build of it.
module DependentExtension
  FIXTURE = File.join(TaoSuite::ROOT, "test", "fixtures", "dependent")

  # The Ruby files of the fixture's gem.
  RUBY = %w[ferro_tao_dependent.rb through.rb].freeze

  # The library crates a gem that uses ferro-tao writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-tao
  # requires carries one, but ferro-std; ferro-magnus carries the patched
  # magnus too, and four gems the core crate that their library links.
  LIBRARY_CRATES = TaoSuite::NEEDED_FEATURES.drop(1).zip(TaoSuite::LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(TaoSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    **%w[dpi form_urlencoded raw_window_handle url].to_h do |name|
      [File.join(File.dirname(TaoSuite.lib_of("ferro/#{name}")), "ext", "ferro_#{name}_core"), "ext/ferro_#{name}_core"]
    end,
    File.join(TaoSuite::ROOT, "ext", "ferro_tao_core") => "ext/ferro_tao_core",
    File.join(TaoSuite::ROOT, "ext", "ferro_tao_dylib") => "ext/ferro_tao_dylib"
  ).freeze

  # The folder of the fixture's gem, built once for the whole process, which
  # is removed when the tests end.
  def self.folder
    @folder ||= build(Dir.mktmpdir("ferro-tao-dependent"))
  end

  # The file the fixture's gem is required by, in +folder+.
  def self.loader(folder = self.folder)
    File.join(folder, "ferro_tao_dependent.rb")
  end

  # The file that has ferro-tao's methods run the fixture's.
  def self.through
    File.join(folder, "through.rb")
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as such a gem's extconf.rb builds its extension: with ferro-std's
  # toolchain, and with std as a shared library in every crate, the dylibs among
  # them. rb-sys's build script binds the headers of this Ruby.
  def self.build(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    toolchain = FerroStdToolchain.of
    env = TaoSuite::UNBUNDLED.merge("RUSTFLAGS" => toolchain.rustflags.join(" "), "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    install(toolchain, dir)
  end
  private_class_method :build

  # Puts the extension the build left under +dir+ in a folder of its own,
  # with the gem's Ruby files.
  def self.install(toolchain, dir)
    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "gem").tap do |folder|
      FileUtils.mkdir_p(folder)
      FileUtils.cp(built, File.join(folder, "dependent.#{RbConfig::CONFIG['DLEXT']}"))
      RUBY.each { |file| FileUtils.cp(File.join(FIXTURE, file), folder) }
    end
  end
  private_class_method :install

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+, linked as extconf.rb links the gem's extension,
  # for the target it builds for. The crates come from Cargo's cache, where
  # the gem's own compile put them.
  def self.cargo_command(toolchain, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *target, "--", *toolchain.rustc_args]
  end
  private_class_method :cargo_command

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, tao, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  folder
end
