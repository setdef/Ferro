# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(UrlSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(UrlSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# Another Ferro gem's extension, built in a workspace of its own against
# url's shared library and kept in a folder without it, loads once
# ferro-url is loaded and fails without it: the system's loader gives it
# the copy ferro-url put in the process, and it calls url's code there.
# It takes a Url ferro-url made as url's Url, and ferro-url takes one it
# made, since the type record magnus checks each against is in the library
# (gems/url/docs/contributors/design.md, "A gem that uses ferro-url",
# "Wrapped types"). test/fixtures/dependent stands for that extension.
class TestSharing < Minitest::Test
  include UrlSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-url writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-url
  # requires carries one, but ferro-std, and ferro-magnus carries the
  # patched magnus too.
  LIBRARY_CRATES = NEEDED_FEATURES.drop(1).zip(LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(UrlSuite.lib_of("ferro/form_urlencoded")), "ext", "ferro_form_urlencoded_core") => "ext/ferro_form_urlencoded_core",
    File.join(File.dirname(UrlSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_url_dylib") => "ext/ferro_url_dylib",
    File.join(ROOT, "ext", "ferro_url_core") => "ext/ferro_url_core"
  ).freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-url-dependent"))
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
  # magnus, url, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  extension

  # Runs +script+ in a child Ruby that requires each of +features+ first,
  # and answers its standard output, standard error, and status.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    Open3.capture3(UNBUNDLED.merge("PATH" => UrlSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-",
      stdin_data: "#{requires}\n#{script}")
  end

  # It writes b\u00FCcher.example as url does as it loads, with url's code,
  # which it imports from the shared library by name.
  def test_the_extension_runs_on_url_once_ferro_url_is_loaded
    printed, errors, status = load_in_child("ferro/url", TestSharing.extension, script: "print FerroUrlDependent::ASCII")

    assert_predicate status, :success?, errors
    assert_equal "https://xn--bcher-kva.example/", printed
  end

  # The extension takes a Url ferro-url made as url's, where magnus would
  # raise TypeError for one whose type record were the gem's extension's.
  def test_the_extension_takes_a_url_ferro_url_made
    script = %(print FerroUrlDependent.path(Ferro::Url::Url.parse("https://example.com/a/b").__send__(:native)))
    printed, errors, status = load_in_child("ferro/url", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal "/a/b", printed
  end

  # ferro-url reads and changes a Url the extension made.
  def test_ferro_url_takes_a_url_the_extension_made
    script = <<~RUBY
      url = Ferro::Url::Url.allocate
      url.__send__(:initialize_native, FerroUrlDependent.parse)
      url.set_query("q=1")
      print url.as_str
    RUBY
    printed, errors, status = load_in_child("ferro/url", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal "https://example.com/made?q=1", printed
  end

  # ferro-idna and ferro-form_urlencoded put every library but url's in the
  # process.
  def test_the_extension_without_ferro_url_finds_no_url
    _, errors, status = load_in_child("ferro/idna", "ferro/form_urlencoded", TestSharing.extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-url's.
  def test_the_extension_imports_the_library_ferro_url_carries
    assert_includes File.binread(TestSharing.extension), UrlSuite.dylib
  end
end
