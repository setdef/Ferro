# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"
require "fileutils"
require "open3"

# extconf.rb builds with the toolchain of the ferro-std that needs.yml
# lists, beside the gem in a checkout or else installed, and stops before
# anything builds on a machine that has another rustc, or an installed gem
# that lacks a gem it needs.
class TestExtconf < Minitest::Test
  include NotifySuite

  # What the gem requires of each Ferro gem it needs.
  NEEDS = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_notify_rust", "needs.yml"))

  EXTCONF = File.join(ROOT, "ext", "ferro_notify_rust", "extconf.rb")

  # Runs extconf.rb of a copy of the gem in +dir+, where RubyGems finds no
  # Ferro gem installed, and answers its output and status.
  private def configure_installed(dir)
    ext = File.join(dir, "notify_rust", "ext", "ferro_notify_rust")
    FileUtils.mkdir_p(ext)
    %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_notify_rust", file), ext) }
    # The gems rb_sys's mkmf needs are where the bundle put rb_sys, and no
    # Ferro gem is installed there or in the empty GEM_HOME.
    gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }

    Open3.capture2e(UNBUNDLED.merge(gems), RbConfig.ruby, File.join(ext, "extconf.rb"), chdir: dir)
  end

  # Ruby stands for a rustc of another release: what it prints for -V is not
  # the pinned one's.
  def test_another_rustc_is_refused_before_anything_builds
    Dir.mktmpdir("ferro-notify_rust-rustc") do |dir|
      # rb_sys, which mkmf needs, is where the bundle put it.
      env = UNBUNDLED.merge("RUSTC" => RbConfig.ruby, "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir)
      output, status = Open3.capture2e(env, RbConfig.ruby, EXTCONF, chdir: dir)

      refute_predicate status, :success?
      assert_includes output, "ferro-notify_rust builds with the toolchain of ferro-std #{NEEDS.fetch('ferro-std')}."
      assert_includes output, "rustup toolchain install"
      refute_path_exists File.join(dir, "Makefile")
    end
  end

  def test_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-notify_rust-installed") do |dir|
      output, status = configure_installed(dir)

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (#{Gem::Requirement.new(NEEDS.fetch('ferro-std'))})"
    end
  end
end
