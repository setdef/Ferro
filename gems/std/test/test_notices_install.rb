# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# What an install from source does for the license notices of its crates, as
# ferro-std's toolchain adds it to every gem's create_rust_makefile
# (gems/std/docs/contributors/design.md, "License notices").
class TestNoticesInstall < Minitest::Test
  include StdSuite

  Config = Struct.new(:features, :extra_cargo_args, :target)

  # Stands for FerroStdCrates: answers +packages+, and records what it was
  # asked.
  class Crates
    attr_reader :asked

    def initialize(packages)
      @packages = packages
    end

    def of(manifest, **given)
      @asked = [manifest, given]
      raise FerroStdCrates::Failure, "cargo metadata failed" unless @packages

      self
    end

    def linked
      @packages
    end
  end

  def setup
    @dir = Dir.mktmpdir("ferro-std-install")
    @source = File.join(@dir, "gem", "ext", "ferro_kdl")
    @build = File.join(@dir, "build")
    FileUtils.mkdir_p([@source, @build, File.join(@dir, "gem", "LICENSES")])
    File.write(File.join(@dir, "gem", "LICENSES", "Apache-2.0.txt"), "")
    File.write(makefile, "install-so:\n")
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  private def makefile
    File.join(@build, "Makefile")
  end

  private def installed(name = "LICENSE-DEPENDENCIES.md")
    File.read(File.join(@build, "licenses", name), encoding: "UTF-8")
  end

  private def crate(name, license, text = nil)
    dir = File.join(@dir, name)
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "LICENSE"), text) if text
    { "name" => name, "version" => "1.0.0", "license" => license, "manifest_path" => File.join(dir, "Cargo.toml") }
  end

  private def install(crates, config: Config.new([], ["--locked"], nil), env: {})
    FerroStdNoticesInstall.new(@source, config, build: @build, env:, crates:)
  end

  # Adds the notices of +packages+ to the build, and answers what was printed.
  private def add(packages, **)
    capture_io { install(Crates.new(packages), **).add_to_makefile }.last
  end

  def test_make_installs_the_notices_and_the_license_texts_that_the_gem_lacks
    printed = add([crate("bytes", "MIT", "Copyright (c) 2018 Carl Lerche"), crate("kdl", "Apache-2.0")])

    assert_includes installed, "## bytes 1.0.0"
    assert_equal "Copyright (c) 2018 Carl Lerche", installed("MIT.txt")
    assert_includes File.read(makefile), %($(INSTALL_DATA) "licenses/LICENSE-DEPENDENCIES.md" "licenses/MIT.txt" $(RUBYARCHDIR)/licenses)
    assert_includes File.read(makefile), "install-so: install-ferro-notices\n"
    assert_includes printed, "Cargo downloads the ones it lacks"
  end

  def test_an_extension_that_links_no_crate_has_no_notices
    add([])

    assert_equal "install-so:\n", File.read(makefile)
    refute_path_exists File.join(@build, "licenses")
  end

  def test_an_install_goes_on_where_cargo_does_not_answer_and_the_notices_say_so
    printed = add(nil)

    assert_includes printed, "can't be gathered: cargo metadata failed"
    assert_includes installed, "    cargo metadata failed\n"
    assert_includes File.read(makefile), %("licenses/LICENSE-DEPENDENCIES.md")
  end

  def test_an_install_goes_on_where_no_crate_has_the_text_of_its_license
    add([crate("objc2", "MIT")])

    assert_includes installed, "## objc2 1.0.0"
    assert_includes installed, "## License texts that no package has\n\n- no license file for MIT is in the package of objc2 1.0.0\n"
  end

  def test_a_second_build_leaves_nothing_of_the_first
    add([crate("bytes", "MIT", "MIT")])
    add([crate("kdl", "Apache-2.0")])

    assert_equal %w[LICENSE-DEPENDENCIES.md], Dir.children(File.join(@build, "licenses"))
  end

  def test_cargo_is_asked_for_the_build_that_extconf_chose
    crates = Crates.new([])
    config = Config.new(%w[v1 test-hooks], %w[--locked --no-default-features --jobs 2 --config net.offline=true], "x86_64-unknown-linux-musl")
    capture_io { install(crates, config:).add_to_makefile }

    options = %w[--locked --no-default-features --config net.offline=true --features v1,test-hooks]
    assert_equal [File.join(@source, "Cargo.toml"), { target: "x86_64-unknown-linux-musl", options: }], crates.asked
  end

  def test_rb_syss_variables_take_the_place_of_what_extconf_chose
    env = { "RB_SYS_EXTRA_CARGO_ARGS" => "--offline --features=v1", "RB_SYS_CARGO_FEATURES" => "v1-fallback" }

    assert_equal %w[--offline --features=v1 --features v1-fallback], install(Crates.new([]), env:).options
  end

  # An object with rb_sys's create_rust_makefile, as the main object of an
  # extconf.rb is.
  class Extconf
    def create_rust_makefile(target)
      yield Config.new(["for-#{target}"], [], nil)
      File.write("Makefile", "install-so:\n")
    end
  end

  # Runs the block in the build folder, as mkmf has it run in an extconf.rb of
  # the gem.
  private def from_source(&)
    before = $srcdir
    $srcdir = @source
    Dir.chdir(@build, &)
  ensure
    $srcdir = before
  end

  def test_an_extconf_that_loads_the_toolchain_makes_its_makefile_with_the_notices
    extconf = Extconf.new.extend(FerroStdNoticesInstall::Makefile)
    given = nil
    from_source { capture_io { extconf.create_rust_makefile("kdl") { |config| given = config } } }

    assert_equal ["for-kdl"], given.features
    assert_includes File.read(makefile), "install-ferro-notices"
  end
end
