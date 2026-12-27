# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "fileutils"
require "tmpdir"

# extconf.rb builds with the toolchain of the ferro-std that needs.yml
# lists, against the library crate of the ferro-rb_sys it lists: each
# beside the gem in a checkout, which every compile in the repository takes,
# or else installed. An installed gem with no such gem installed stops
# before anything builds: without ferro-std, with RubyGems' message, since
# FerroStdNeeds comes from ferro-std, and without ferro-rb_sys, saying what
# to install.
class TestExtconf < Minitest::Test
  include TimeSuite

  # Runs extconf.rb of a copy of the gem in +dir+, where RubyGems finds
  # neither ferro-std nor ferro-rb_sys installed, and answers its output
  # and status.
  private def configure(dir)
    ext = File.join(dir, "time", "ext", "ferro_time")
    FileUtils.mkdir_p(ext)
    %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_time", file), ext) }
    internal = File.join(dir, "time", "lib", "ferro", "time", "internal")
    FileUtils.mkdir_p(internal)
    FileUtils.cp(File.join(ROOT, "lib", "ferro", "time", "internal", "features.rb"), internal)
    # The gems rb_sys's mkmf needs are where the bundle put rb_sys, and no
    # Ferro gem is installed there or in the empty GEM_HOME.
    gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }

    Open3.capture2e(UNBUNDLED.merge(gems), RbConfig.ruby, File.join(ext, "extconf.rb"), chdir: dir)
  end

  def test_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-time-installed") do |dir|
      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (= #{Ferro::Std::VERSION})"
    end
  end

  def test_an_installed_gem_without_its_ferro_rb_sys_says_to_install_it
    Dir.mktmpdir("ferro-time-installed") do |dir|
      std = File.join(dir, "std")
      FileUtils.mkdir_p(File.join(std, "ext", "ferro_std"))
      std_ext = File.join(File.dirname(TimeSuite.lib_of("ferro/std")), "ext", "ferro_std")
      %w[toolchain.rb needs.rb].each { |file| FileUtils.cp(File.join(std_ext, file), File.join(std, "ext", "ferro_std")) }
      File.write(File.join(std, "ferro-std.gemspec"), "")

      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, "gem install ferro-rb_sys -v #{Ferro::RbSys::VERSION}"
    end
  end
end
