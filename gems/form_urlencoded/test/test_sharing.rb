# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require File.join(File.dirname(FormUrlencodedSuite::LIBS[4]), "ext", "ferro_rb_sys", "library_crate")

# Another Ferro gem's extension, built in a workspace of its own against
# the shared libraries of form_urlencoded and percent-encoding, and kept in
# a folder without them, loads once ferro-form_urlencoded is loaded and
# fails without it: the system's loader gives it the copies the gems put in
# the process, and it calls both crates' code there. rustc builds it only
# because form_urlencoded's library takes percent-encoding from
# ferro-percent_encoding's rather than holding a copy, since rustc refuses a
# crate that uses two shared libraries which each contain a third
# (gems/form_urlencoded/docs/contributors/design.md, "percent-encoding",
# "A gem that uses ferro-form_urlencoded"). test/fixtures/dependent stands
# for that extension.
class TestSharing < Minitest::Test
  include FormUrlencodedSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-form_urlencoded writes into
  # its folder, as its extconf.rb writes them, each from the gem that
  # carries it: the crate's folder there, and the folder it goes to.
  LIBRARY_CRATES = {
    File.join(File.dirname(LIBS[4]), "ext", "ferro_rb_sys_dylib") => "ext/ferro_rb_sys_dylib",
    File.join(File.dirname(LIBS[3]), "ext", "ferro_bytes_dylib") => "ext/ferro_bytes_dylib",
    File.join(File.dirname(LIBS[2]), "ext", "ferro_magnus_dylib") => "ext/ferro_magnus_dylib",
    File.join(File.dirname(LIBS[2]), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(File.dirname(LIBS[1]), "ext", "ferro_percent_encoding_dylib") => "ext/ferro_percent_encoding_dylib",
    File.join(ROOT, "ext", "ferro_form_urlencoded_core") => "ext/ferro_form_urlencoded_core",
    File.join(ROOT, "ext", "ferro_form_urlencoded_dylib") => "ext/ferro_form_urlencoded_dylib",
  }.freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-form_urlencoded-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as extconf.rb builds the gem's extension: with ferro-std's
  # toolchain, and with std as a shared library in every crate, the dylibs
  # of rb-sys, bytes, magnus, percent-encoding, and form_urlencoded among
  # them. rb-sys's build script binds the headers of this Ruby. Answers the
  # extension's path there.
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
    in_child("#{requires}\n#{script}", env: { "PATH" => FormUrlencodedSuite.path_without_native })
  end

  # It serializes "a b&c" and percent encodes "a b" as it loads, with the
  # crates' code, which it imports from the shared libraries by name.
  def test_the_extension_runs_on_the_crates_once_ferro_form_urlencoded_is_loaded
    printed, errors, status = load_in_child("ferro/form_urlencoded", TestSharing.extension,
      script: "print FerroFormUrlencodedDependent::SERIALIZED, ' ', FerroFormUrlencodedDependent::ENCODED")

    assert_predicate status, :success?, errors
    assert_equal "a+b%26c a%20b", printed
  end

  # The extension takes a Parse ferro-form_urlencoded made as the crate's,
  # where magnus would raise TypeError for one whose type record were the
  # gem's extension's.
  def test_the_extension_takes_a_parse_ferro_form_urlencoded_made
    script = %(print FerroFormUrlencodedDependent.first_name(Ferro::FormUrlencoded.parse("a=1").__send__(:native)))
    printed, errors, status = load_in_child("ferro/form_urlencoded", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal "a", printed
  end

  def test_ferro_form_urlencoded_takes_a_parse_the_extension_made
    script = %(print Ferro::FormUrlencoded::Parse.__send__(:new, FerroFormUrlencodedDependent.parse).to_a)
    printed, errors, status = load_in_child("ferro/form_urlencoded", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal %([["made", "1"]]), printed
  end

  # ferro-percent_encoding puts std, rb-sys, bytes, magnus, and
  # percent-encoding in the process, and not form_urlencoded.
  def test_the_extension_without_ferro_form_urlencoded_finds_no_form_urlencoded
    _, errors, status = load_in_child("ferro/percent_encoding", TestSharing.extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-form_urlencoded's.
  def test_the_extension_imports_the_library_ferro_form_urlencoded_carries
    assert_includes File.binread(TestSharing.extension), FormUrlencodedSuite.dylib
  end
end
