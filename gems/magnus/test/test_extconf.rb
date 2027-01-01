# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"
require "yaml"

# extconf.rb builds with the toolchain of the ferro-std that needs.yml
# lists, against the library crates of the ferro-rb_sys and the ferro-bytes
# it lists: each beside the gem in a checkout, which every compile in the
# repository takes, or else installed. An installed gem with one of them
# missing stops before anything builds: without ferro-std, with RubyGems'
# message, since FerroStdNeeds comes from ferro-std, and without another,
# saying what to install.
class TestExtconf < Minitest::Test
  include MagnusSuite

  # What the gem requires of each Ferro gem it needs.
  NEEDS = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_magnus", "needs.yml"))

  # Runs extconf.rb of a copy of the gem in +dir+, where RubyGems finds no
  # Ferro gem installed, and the gems of +beside+, by short name, stand
  # beside it as in a checkout, with what extconf.rb reads of them. Answers
  # its output and status.
  private def configure(dir, beside: [])
    ext = File.join(dir, "magnus", "ext", "ferro_magnus")
    FileUtils.mkdir_p(ext)
    %w[extconf.rb needs.yml].each { |file| FileUtils.cp(File.join(ROOT, "ext", "ferro_magnus", file), ext) }
    beside.each { |short| stand_beside(dir, short) }
    # The gems rb_sys's mkmf needs are where the bundle put rb_sys, and no
    # Ferro gem is installed there or in the empty GEM_HOME.
    gems = { "GEM_HOME" => File.join(dir, "home"), "GEM_PATH" => Gem.loaded_specs.fetch("rb_sys").base_dir }

    Open3.capture2e(UNBUNDLED.merge(gems), RbConfig.ruby, File.join(ext, "extconf.rb"), chdir: dir)
  end

  # A gem's folder in +dir+, as a checkout holds it, with only what
  # extconf.rb loads from it.
  private def stand_beside(dir, short)
    gem = File.join(dir, short)
    FileUtils.mkdir_p(gem)
    File.write(File.join(gem, "ferro-#{short}.gemspec"), "")
    return unless short == "std"

    FileUtils.mkdir_p(File.join(gem, "ext", "ferro_std"))
    Dir.glob("*.rb", base: File.join(File.dirname(LIBS.last), "ext", "ferro_std")).each do |file|
      FileUtils.cp(File.join(File.dirname(LIBS.last), "ext", "ferro_std", file), File.join(gem, "ext", "ferro_std"))
    end
  end

  def test_an_installed_gem_without_its_ferro_std_says_which_ferro_std_rubygems_finds_no
    Dir.mktmpdir("ferro-magnus-installed") do |dir|
      output, status = configure(dir)

      refute_predicate status, :success?
      assert_includes output, "Could not find 'ferro-std' (#{Gem::Requirement.new(NEEDS.fetch('ferro-std'))})"
    end
  end

  def test_an_installed_gem_without_its_ferro_rb_sys_says_to_install_it
    Dir.mktmpdir("ferro-magnus-installed") do |dir|
      output, status = configure(dir, beside: %w[std])

      refute_predicate status, :success?
      assert_includes output, %(gem install ferro-rb_sys -v "#{NEEDS.fetch('ferro-rb_sys')}")
    end
  end

  def test_an_installed_gem_without_its_ferro_bytes_says_to_install_it
    Dir.mktmpdir("ferro-magnus-installed") do |dir|
      output, status = configure(dir, beside: %w[std rb_sys])

      refute_predicate status, :success?
      assert_includes output, %(gem install ferro-bytes -v "#{NEEDS.fetch('ferro-bytes')}")
    end
  end
end
