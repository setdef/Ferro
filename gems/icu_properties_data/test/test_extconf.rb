# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Unicode-3.0
#++

require "test_helper"
require "yaml"

# extconf.rb builds with the toolchain of the ferro-std that needs.yml
# lists, against the library crate of the ferro-rb_sys it lists: each
# beside the gem in a checkout, which every compile in the repository takes,
# or else installed. An installed gem with no such gem installed stops
# before anything builds: without ferro-std, with RubyGems' message, since
# FerroStdNeeds comes from ferro-std, and without ferro-rb_sys, saying what
# to install.
class TestExtconf < Minitest::Test
  include IcuPropertiesDataSuite

  # What the gem requires of each Ferro gem it needs.
  NEEDS = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_icu_properties_data", "needs.yml"))

  # Runs extconf.rb of a copy of the gem in +dir+, where RubyGems finds
  # neither ferro-std nor ferro-rb_sys installed, and answers its output
  # and status.
  private def configure(dir)
    ext = File.join(dir, "icu_properties_data", "ext", "ferro_icu_properties_data")
    FileUtils.mkdir_p(ext)
    %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_icu_properties_data", file), ext) }
    # The gems rb_sys's mkmf needs are where the bundle put rb_sys, and no
    # Ferro gem is installed there or in the empty GEM_HOME.
    gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }

    Open3.capture2e(UNBUNDLED.merge(gems), RbConfig.ruby, File.join(ext, "extconf.rb"), chdir: dir)
  end

  def test_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-icu_properties_data-installed") do |dir|
      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (#{Gem::Requirement.new(NEEDS.fetch('ferro-std'))})"
    end
  end

  def test_an_installed_gem_without_its_ferro_rb_sys_says_to_install_it
    Dir.mktmpdir("ferro-icu_properties_data-installed") do |dir|
      std = File.join(dir, "std")
      FileUtils.mkdir_p(File.join(std, "ext", "ferro_std"))
      Dir.glob("*.rb", base: File.join(File.dirname(LIBS.last), "ext", "ferro_std")).each do |file|
        FileUtils.cp(File.join(File.dirname(LIBS.last), "ext", "ferro_std", file), File.join(std, "ext", "ferro_std"))
      end
      File.write(File.join(std, "ferro-std.gemspec"), "")

      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, %(gem install ferro-rb_sys -v "#{NEEDS.fetch('ferro-rb_sys')}")
    end
  end
end
