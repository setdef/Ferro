# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(UrlpatternSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(UrlpatternSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# Another Ferro gem's extension, built in a workspace of its own against
# urlpattern's shared library and kept in a folder without it, loads once
# ferro-urlpattern is loaded and fails without it: the system's loader gives
# it the copy ferro-urlpattern put in the process, and it calls urlpattern's
# code there. It takes the values ferro-urlpattern made as urlpattern's, and
# ferro-urlpattern takes the ones it made, since the type record magnus
# checks each against is in the library
# (gems/urlpattern/docs/contributors/design.md, "A gem that uses
# ferro-urlpattern", "Wrapped types"). test/fixtures/dependent stands for
# that extension.
class TestSharing < Minitest::Test
  include UrlpatternSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-urlpattern writes into its
  # folder, as its extconf.rb writes them, each from the gem that carries it:
  # the crate's folder there, and the folder it goes to. Every gem
  # ferro-urlpattern requires carries one, but ferro-std, ferro-magnus carries
  # the patched magnus too, and ferro-url and ferro-form_urlencoded the Rust
  # their libraries link.
  LIBRARY_CRATES = NEEDED_FEATURES.drop(1).zip(LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(UrlpatternSuite.lib_of("ferro/form_urlencoded")), "ext", "ferro_form_urlencoded_core") => "ext/ferro_form_urlencoded_core",
    File.join(File.dirname(UrlpatternSuite.lib_of("ferro/url")), "ext", "ferro_url_core") => "ext/ferro_url_core",
    File.join(File.dirname(UrlpatternSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_urlpattern_dylib") => "ext/ferro_urlpattern_dylib"
  ).freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-urlpattern-dependent"))
  end

  # Copies the fixture into +dir+ with the library crates in it, and builds
  # it there as extconf.rb builds the gem's extension: with ferro-std's
  # toolchain, and with std as a shared library in every crate, the dylibs
  # among them. rb-sys's build script binds the headers of this Ruby.
  # Answers the extension's path there.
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
  # magnus, urlpattern, and the crates below them, which can take longer than
  # the test watchdog gives one test.
  extension

  # Runs +script+ in a child Ruby that requires each of +features+ first,
  # and answers its standard output, standard error, and status.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.to_s.dump}" }.join("\n")
    Open3.capture3(UNBUNDLED.merge("PATH" => UrlpatternSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-",
      stdin_data: "#{requires}\n#{script}")
  end

  # What +script+ prints in a child with ferro-urlpattern and the fixture.
  private def printed_by(script)
    printed, errors, status = load_in_child("ferro/urlpattern", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    printed
  end

  def test_the_extension_takes_a_regexp_ferro_urlpattern_made
    script = %(print FerroUrlpatternDependent.pattern_string(Ferro::Urlpattern::Quirks::EcmaRegexp.parse("a+", "u", false)))

    assert_equal "a+", printed_by(script)
  end

  def test_ferro_urlpattern_takes_a_regexp_the_extension_made
    script = %(print FerroUrlpatternDependent.ecma("a+").matches("aa").inspect)

    assert_equal "[]", printed_by(script)
  end

  def test_the_extension_takes_a_pattern_ferro_urlpattern_made
    script = <<~RUBY
      init = Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/a/:b")
      pattern = Ferro::Urlpattern::UrlPattern.parse(init, Ferro::Urlpattern::UrlPatternOptions.default)
      print FerroUrlpatternDependent.pathname(pattern.instance_variable_get(:@native))
    RUBY

    assert_equal "/a/:b", printed_by(script)
  end

  def test_ferro_urlpattern_takes_a_pattern_the_extension_made
    script = <<~RUBY
      url = Ferro::Url::Url.parse("https://example.com/made")
      native = FerroUrlpatternDependent.parse("/made")
      input = Ferro::Urlpattern::UrlPatternMatchInput::Url.new(url)
      print native.test(input.__send__(:to_native))
    RUBY

    assert_equal "true", printed_by(script)
  end

  # ferro-url and ferro-regex put every library but urlpattern's in the
  # process.
  def test_the_extension_without_ferro_urlpattern_finds_no_urlpattern
    _, errors, status = load_in_child("ferro/url", "ferro/regex", "ferro/icu_properties", TestSharing.extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-urlpattern's.
  def test_the_extension_imports_the_library_ferro_urlpattern_carries
    assert_includes File.binread(TestSharing.extension), UrlpatternSuite.dylib
  end
end
