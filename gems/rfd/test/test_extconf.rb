# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "yaml"
require "fileutils"
require "tmpdir"
require File.join(File.dirname(RfdSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")

# extconf.rb builds with the toolchain of the ferro-std that needs.yml
# lists, against the library crates of the gems it lists: each beside the
# gem in a checkout, which every compile in the repository takes, or else
# installed. An installed gem with no such gem installed stops before
# anything builds: without ferro-std, with RubyGems' message, since
# FerroStdNeeds comes from ferro-std, and without ferro-rb_sys, saying what
# to install.
class TestExtconf < Minitest::Test
  include RfdSuite

  # What the gem requires of each Ferro gem it needs.
  NEEDS = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_rfd", "needs.yml"))

  # Runs extconf.rb of a copy of the gem in +dir+, where RubyGems finds
  # neither ferro-std nor ferro-rb_sys installed, and answers its output
  # and status.
  private def configure(dir)
    ext = File.join(dir, "rfd", "ext", "ferro_rfd")
    FileUtils.mkdir_p(ext)
    %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_rfd", file), ext) }
    # The gems rb_sys's mkmf needs are where the bundle put rb_sys, and no
    # Ferro gem is installed there or in the empty GEM_HOME.
    gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }

    Open3.capture2e(UNBUNDLED.merge(gems), RbConfig.ruby, File.join(ext, "extconf.rb"), chdir: dir)
  end

  # The refusal comes before extconf.rb writes a Makefile, so nothing builds.
  def test_another_rustc_is_refused_before_anything_builds
    Dir.mktmpdir("ferro-rfd-rustc") do |dir|
      gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }
      output, status = Open3.capture2e(UNBUNDLED.merge(gems, "RUSTC" => File.join(dir, "no-rustc")), RbConfig.ruby,
        File.join(ROOT, "ext", "ferro_rfd", "extconf.rb"), chdir: dir)

      refute_predicate status, :success?
      assert_includes output, "ferro-rfd builds with the toolchain of ferro-std #{NEEDS.fetch('ferro-std')}."
      assert_includes output, "builds with rustc #{FerroStdToolchain::RUST}"
      refute_path_exists File.join(dir, "Makefile")
    end
  end

  def test_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-rfd-installed") do |dir|
      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (#{Gem::Requirement.new(NEEDS.fetch('ferro-std'))})"
    end
  end

  def test_an_installed_gem_without_its_ferro_rb_sys_says_to_install_it
    Dir.mktmpdir("ferro-rfd-installed") do |dir|
      std = File.join(dir, "std")
      FileUtils.mkdir_p(File.join(std, "ext", "ferro_std"))
      std_ext = File.join(File.dirname(RfdSuite.lib_of("ferro/std")), "ext", "ferro_std")
      Dir.glob("*.rb", base: std_ext).each { |file| FileUtils.cp(File.join(std_ext, file), File.join(std, "ext", "ferro_std")) }
      record = File.join("ferro", "std", "internal", "library_features.rb")
      FileUtils.mkdir_p(File.dirname(File.join(std, "lib", record)))
      FileUtils.cp(File.join(RfdSuite.lib_of("ferro/std"), record), File.join(std, "lib", record))
      File.write(File.join(std, "ferro-std.gemspec"), "")

      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, %(gem install ferro-rb_sys -v "#{NEEDS.fetch('ferro-rb_sys')}")
    end
  end
end
