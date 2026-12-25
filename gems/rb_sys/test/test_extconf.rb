# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# extconf.rb builds with the toolchain of the ferro-std that needs.yml
# lists: beside the gem in a checkout, which every compile in the
# repository takes, or else installed. An installed gem with no such
# ferro-std installed stops before anything builds, with RubyGems' message
# that names the ferro-std it finds no copy of.
class TestExtconf < Minitest::Test
  include RbSysSuite

  def test_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-rb_sys-installed") do |dir|
      ext = File.join(dir, "ferro-rb_sys-#{Ferro::RbSys::VERSION}", "ext", "ferro_rb_sys")
      FileUtils.mkdir_p(ext)
      %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_rb_sys", file), ext) }
      # The gems rb_sys's mkmf needs are where the bundle put rb_sys, and
      # no ferro-std is installed there or in the empty GEM_HOME.
      gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }

      output, status = Open3.capture2e(UNBUNDLED.merge(gems), RbConfig.ruby, File.join(ext, "extconf.rb"), chdir: dir)

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (= #{Ferro::Std::VERSION})"
    end
  end
end
