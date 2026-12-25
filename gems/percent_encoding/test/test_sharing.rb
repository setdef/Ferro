# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require File.join(File.dirname(PercentEncodingSuite::LIBS[3]), "ext", "ferro_rb_sys", "library_crate")

# Another Ferro gem's extension, built in a workspace of its own against
# percent-encoding's shared library and kept in a folder without it, loads
# once ferro-percent_encoding is loaded and fails without it: the system's
# loader gives it the copy ferro-percent_encoding put in the process, and
# it calls percent-encoding's code there. It takes a
# Ferro::PercentEncoding::AsciiSet as percent-encoding's AsciiSet, and
# ferro-percent_encoding takes one it made, since the type record magnus
# checks each against is in the library
# (gems/percent_encoding/docs/contributors/design.md, "A gem that uses
# ferro-percent_encoding", "Wrapped types"). test/fixtures/dependent
# stands for that extension.
class TestSharing < Minitest::Test
  include PercentEncodingSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-percent_encoding writes into
  # its folder, as its extconf.rb writes them, each from the gem that
  # carries it: the crate's folder there, and the folder it goes to.
  LIBRARY_CRATES = {
    File.join(File.dirname(LIBS[3]), "ext", "ferro_rb_sys_dylib") => "vendor/ferro_rb_sys_dylib",
    File.join(File.dirname(LIBS[2]), "ext", "ferro_bytes_dylib") => "vendor/ferro_bytes_dylib",
    File.join(File.dirname(LIBS[1]), "ext", "ferro_magnus_dylib") => "vendor/ferro_magnus_dylib",
    File.join(File.dirname(LIBS[1]), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_percent_encoding_dylib") => "ext/ferro_percent_encoding_dylib",
  }.freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-percent_encoding-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as extconf.rb builds the gem's extension: with ferro-std's
  # toolchain, and with std as a shared library in every crate, the dylibs
  # of rb-sys, bytes, magnus, and percent-encoding among them. rb-sys's
  # build script binds the headers of this Ruby. Answers the extension's
  # path there.
  def self.build_extension(dir)
    Minitest.after_run { FileUtils.rm_rf(dir) }
    workspace = File.join(dir, "dependent")
    FileUtils.cp_r(FIXTURE, workspace)
    LIBRARY_CRATES.each do |source, folder|
      FerroRbSysLibraryCrate.new(source:, folder:).write(workspace)
    end
    toolchain = FerroStdToolchain.of
    env = UNBUNDLED.merge("RUSTFLAGS" => "-C prefer-dynamic", "RUBY" => RbConfig.ruby)
    output, status = Open3.capture2e(env, *cargo_command(toolchain, workspace, dir))
    raise "the fixture did not build:\n#{output}" unless status.success?

    built = File.join(dir, "target", *toolchain.target, "release", "#{'lib' unless Gem.win_platform?}dependent.#{RbConfig::CONFIG['SOEXT']}")
    File.join(dir, "ext", "dependent.#{RbConfig::CONFIG['DLEXT']}").tap do |extension|
      FileUtils.mkdir_p(File.dirname(extension))
      FileUtils.cp(built, extension)
    end
  end

  # The Cargo command that builds the fixture's copy in +workspace+ into
  # +dir+, linked as extconf.rb links the gem's extension, for the target it
  # builds for. The crates come from Cargo's cache, where the gem's own
  # compile put them.
  def self.cargo_command(toolchain, workspace, dir)
    target = toolchain.target ? ["--target", toolchain.target] : []
    paths = ["--manifest-path", File.join(workspace, "Cargo.toml"), "--target-dir", File.join(dir, "target")]
    ["cargo", "rustc", "--release", "--lib", "--offline", "--locked", *paths, *target, "--", *toolchain.rustc_args]
  end

  # Built as the file loads, not inside a test: the build compiles rb-sys,
  # magnus, and their build scripts' crates, which can take longer than the
  # test watchdog gives one test.
  extension

  # Runs +script+ in a child Ruby that requires each of +features+ first.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    in_child("#{requires}\n#{script}", env: { "PATH" => PercentEncodingSuite.path_without_native })
  end

  # It percent encodes "a b" as it loads, with percent-encoding's code,
  # which it imports from the shared library by name, and keeps the length
  # of "a%20b".
  def test_the_extension_runs_on_percent_encoding_once_ferro_percent_encoding_is_loaded
    printed, errors, status = load_in_child("ferro/percent_encoding", TestSharing.extension,
      script: "print FerroPercentEncodingDependent::LENGTH")

    assert_predicate status, :success?, errors
    assert_equal "5", printed
  end

  # The extension takes ferro-percent_encoding's NON_ALPHANUMERIC as
  # percent-encoding's, where magnus would raise TypeError for a set whose
  # type record were the gem's extension's.
  def test_the_extension_takes_a_set_ferro_percent_encoding_made
    printed, errors, status = load_in_child("ferro/percent_encoding", TestSharing.extension,
      script: "print FerroPercentEncodingDependent.non_alphanumeric?(Ferro::PercentEncoding::NON_ALPHANUMERIC)")

    assert_predicate status, :success?, errors
    assert_equal "true", printed
  end

  # The extension adds the space to CONTROLS, and ferro-percent_encoding
  # encodes with the set the extension made, as a
  # Ferro::PercentEncoding::AsciiSet: the space is encoded, and the slash
  # isn't.
  def test_ferro_percent_encoding_takes_a_set_the_extension_made
    script = <<~RUBY
      set = FerroPercentEncodingDependent.add(Ferro::PercentEncoding::CONTROLS, " ".ord)
      print set.class, " ", Ferro::PercentEncoding.utf8_percent_encode("a b/c", set).to_s
    RUBY
    printed, errors, status = load_in_child("ferro/percent_encoding", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal "Ferro::PercentEncoding::AsciiSet a%20b/c", printed
  end

  # ferro-magnus puts std, rb-sys, bytes, and magnus in the process, and
  # not percent-encoding.
  def test_the_extension_without_ferro_percent_encoding_finds_no_percent_encoding
    _, errors, status = load_in_child("ferro/magnus", TestSharing.extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-percent_encoding's.
  def test_the_extension_imports_the_library_ferro_percent_encoding_carries
    assert_includes File.binread(TestSharing.extension), PercentEncodingSuite.dylib
  end
end
