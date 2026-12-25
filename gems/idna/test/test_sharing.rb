# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(IdnaSuite.lib_of("ferro/rb_sys")), "ext", "ferro_rb_sys", "library_crate")
require File.join(File.dirname(IdnaSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# Another Ferro gem's extension, built in a workspace of its own against
# idna's shared library and kept in a folder without it, loads once
# ferro-idna is loaded and fails without it: the system's loader gives it
# the copy ferro-idna put in the process, and it calls idna's code there.
# It takes a deny list ferro-idna made as idna's AsciiDenyList, and
# ferro-idna takes one it made, since the type record magnus checks each
# against is in the library (gems/idna/docs/contributors/design.md, "A gem
# that uses ferro-idna", "Wrapped types"). test/fixtures/dependent stands
# for that extension.
class TestSharing < Minitest::Test
  include IdnaSuite

  FIXTURE = File.join(ROOT, "test", "fixtures", "dependent")

  # The library crates a gem that uses ferro-idna writes into its folder, as
  # its extconf.rb writes them, each from the gem that carries it: the
  # crate's folder there, and the folder it goes to. Every gem ferro-idna
  # requires carries one, but ferro-std, and ferro-magnus carries the
  # patched magnus too.
  LIBRARY_CRATES = NEEDED_FEATURES.drop(1).zip(LIBS.drop(2)).to_h do |feature, lib|
    crate = "ferro_#{feature.delete_prefix('ferro/')}_dylib"
    [File.join(File.dirname(lib), "ext", crate), "ext/#{crate}"]
  end.merge(
    File.join(File.dirname(IdnaSuite.lib_of("ferro/magnus")), "vendor", "magnus_magnus") => "vendor/magnus_magnus",
    File.join(ROOT, "ext", "ferro_idna_dylib") => "ext/ferro_idna_dylib"
  ).freeze

  # The fixture's extension, built once for the whole class into a folder of
  # its own, which is removed when the tests end.
  def self.extension
    @extension ||= build_extension(Dir.mktmpdir("ferro-idna-dependent"))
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
  # magnus, idna, and the crates below them, which can take longer than the
  # test watchdog gives one test.
  extension

  # Runs +script+ in a child Ruby that requires each of +features+ first,
  # and answers its standard output, standard error, and status.
  private def load_in_child(*features, script:)
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    Open3.capture3(UNBUNDLED.merge("PATH" => IdnaSuite.path_without_native), RbConfig.ruby, *INCLUDES, "-",
      stdin_data: "#{requires}\n#{script}")
  end

  # It converts bücher.example to ASCII as it loads, with idna's code, which
  # it imports from the shared library by name.
  def test_the_extension_runs_on_idna_once_ferro_idna_is_loaded
    printed, errors, status = load_in_child("ferro/idna", TestSharing.extension, script: "print FerroIdnaDependent::ASCII")

    assert_predicate status, :success?, errors
    assert_equal "xn--bcher-kva.example", printed
  end

  # The extension takes ferro-idna's URL deny list as idna's, where magnus
  # would raise TypeError for one whose type record were the gem's
  # extension's.
  def test_the_extension_takes_a_deny_list_ferro_idna_made
    script = "print FerroIdnaDependent.url?(Ferro::Idna::AsciiDenyList::URL.__send__(:native))"
    printed, errors, status = load_in_child("ferro/idna", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal "true", printed
  end

  # ferro-idna converts with the STD3 deny list the extension made, which
  # refuses the underscore that URL lets through.
  def test_ferro_idna_takes_a_deny_list_the_extension_made
    script = <<~RUBY
      list = Ferro::Idna::AsciiDenyList.__send__(:from_native, FerroIdnaDependent.std3)
      print list == Ferro::Idna::AsciiDenyList::STD3, " "
      begin
        Ferro::Idna.domain_to_ascii_cow("a_b.example", list)
      rescue Ferro::Idna::Errors => e
        print e.class
      end
    RUBY
    printed, errors, status = load_in_child("ferro/idna", TestSharing.extension, script:)

    assert_predicate status, :success?, errors
    assert_equal "true Ferro::Idna::Errors", printed
  end

  # ferro-icu_properties puts every library but idna's in the process.
  def test_the_extension_without_ferro_idna_finds_no_idna
    _, errors, status = load_in_child("ferro/icu_properties", TestSharing.extension, script: "")

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension names the library it imports by its file name,
  # which is ferro-idna's.
  def test_the_extension_imports_the_library_ferro_idna_carries
    assert_includes File.binread(TestSharing.extension), IdnaSuite.dylib
  end
end
