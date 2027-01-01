# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT
#++

require "test_helper"
require "yaml"

# extconf.rb builds on macOS alone, with the toolchain of the ferro-std that
# needs.yml lists, against the library crate of the ferro-rb_sys it lists:
# each beside the gem in a checkout, which every compile in the repository
# takes, or else installed. It tells the system from RbConfig's host_os, so
# each test gives it one, and every system runs every test.
class TestExtconf < Minitest::Test
  include Objc2UniformTypeIdentifiersSuite

  # What the gem requires of each Ferro gem it needs.
  NEEDS = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_objc2_uniform_type_identifiers", "needs.yml"))

  # Runs the extconf.rb at +extconf+ in +dir+ as a Ruby on +host_os+ would,
  # with +env+ added to its environment, and answers its output and status.
  private def run_extconf(extconf, dir, host_os:, env: {})
    script = %(RbConfig::CONFIG["host_os"] = #{host_os.dump}; load ARGV.fetch(0))
    Open3.capture2e(UNBUNDLED.merge(env), RbConfig.ruby, "-e", script, extconf, chdir: dir)
  end

  # A copy of the gem's extconf.rb and needs.yml below +dir+, where no Ferro
  # gem is beside them.
  private def installed_extconf(dir)
    ext = File.join(dir, "objc2_uniform_type_identifiers", "ext", "ferro_objc2_uniform_type_identifiers")
    FileUtils.mkdir_p(ext)
    %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_objc2_uniform_type_identifiers", file), ext) }
    File.join(ext, "extconf.rb")
  end

  # The gem folders of an install that has rb_sys, where the bundle put it,
  # and no Ferro gem.
  private def gems(dir)
    { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }
  end

  # RubyGems skips make for an extconf.rb that writes no Makefile
  # (Gem::Ext::Builder::NoMakefileError). The Ruby it runs in here finds no
  # gem, rb_sys among them, and no rustc.
  def test_where_no_ferro_gem_uses_objc2_uniform_type_identifiers_it_writes_no_makefile_and_needs_no_rust
    %w[linux-gnu linux-musl mingw32].each do |host_os|
      Dir.mktmpdir("ferro-objc2_uniform_type_identifiers-installed") do |dir|
        empty = File.join(dir, "home")
        output, status = run_extconf(installed_extconf(dir), dir, host_os:,
          env: { "GEM_HOME" => empty, "GEM_PATH" => empty, "RUSTC" => File.join(dir, "no-rustc") })

        assert_predicate status, :success?, output
        assert_includes output, "ferro-objc2_uniform_type_identifiers has nothing to build here"
        assert_empty Dir.glob("**/{Makefile,mkmf.log}", base: dir), host_os
      end
    end
  end

  def test_on_macos_another_rustc_is_refused_before_anything_builds
    Dir.mktmpdir("ferro-objc2_uniform_type_identifiers-rustc") do |dir|
      output, status = run_extconf(File.join(ROOT, "ext", "ferro_objc2_uniform_type_identifiers", "extconf.rb"), dir, host_os: "darwin25",
        env: gems(dir).merge("RUSTC" => File.join(dir, "no-rustc")))

      refute_predicate status, :success?
      assert_includes output, "builds with rustc #{FerroStdToolchain::RUST}"
      refute_path_exists File.join(dir, "Makefile")
    end
  end

  # Without ferro-std the message is RubyGems', since FerroStdNeeds comes
  # from ferro-std.
  def test_on_macos_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-objc2_uniform_type_identifiers-installed") do |dir|
      output, status = run_extconf(installed_extconf(dir), dir, host_os: "darwin25", env: gems(dir))

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (#{Gem::Requirement.new(NEEDS.fetch('ferro-std'))})"
    end
  end

  def test_on_macos_an_installed_gem_without_its_ferro_rb_sys_says_to_install_it
    Dir.mktmpdir("ferro-objc2_uniform_type_identifiers-installed") do |dir|
      std = File.join(dir, "std")
      FileUtils.mkdir_p(File.join(std, "ext", "ferro_std"))
      Dir.glob("*.rb", base: File.join(File.dirname(LIBS.last), "ext", "ferro_std")).each do |file|
        FileUtils.cp(File.join(File.dirname(LIBS.last), "ext", "ferro_std", file), File.join(std, "ext", "ferro_std"))
      end
      File.write(File.join(std, "ferro-std.gemspec"), "")

      output, status = run_extconf(installed_extconf(dir), dir, host_os: "darwin25", env: gems(dir))

      refute_predicate status, :success?
      assert_includes output, %(gem install ferro-rb_sys -v "#{NEEDS.fetch('ferro-rb_sys')}")
    end
  end
end
