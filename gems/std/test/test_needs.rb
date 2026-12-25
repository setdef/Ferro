# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "yaml"
require File.join(StdSuite::ROOT, "ext", "ferro_std", "needs")

# How a gem's extconf.rb finds each Ferro gem its needs.yml lists, at the
# release it lists: beside the gem in a checkout of the repository, or else
# installed (gems/std/docs/contributors/design.md, "Finding the
# gems a gem needs").
class TestNeeds < Minitest::Test
  include StdSuite

  # Stands for RubyGems' installed gems: answers the folder of each
  # installed name and version as Gem::Specification.find_by_name does, and
  # records each request.
  class Installed
    attr_reader :requests

    def initialize(gems = {})
      @gems = gems
      @requests = []
    end

    def find_by_name(name, requirement)
      @requests << [name, requirement]
      dir = @gems.fetch([name, requirement.delete_prefix("= ")]) { raise Gem::MissingSpecError.new(name, requirement) }
      Struct.new(:gem_dir).new(dir)
    end
  end

  # A folder of gems as a checkout holds them, with ferro-bytes's extension
  # folder and its needs.yml, which lists +needs+, for the length of the
  # block.
  private def checkout(needs = { "ferro-std" => "0.1.0", "ferro-rb_sys" => "0.2.0" })
    Dir.mktmpdir("ferro-std-needs") do |dir|
      ext = File.join(dir, "gems", "bytes", "ext", "ferro_bytes")
      FileUtils.mkdir_p(ext)
      File.write(File.join(ext, "needs.yml"), YAML.dump(needs))
      yield File.join(dir, "gems"), ext
    end
  end

  # Puts the gem named +name+ beside ferro-bytes in +gems+, as a checkout
  # holds it, and answers its folder.
  private def beside(gems, name)
    File.join(gems, name.delete_prefix("ferro-")).tap do |dir|
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "#{name}.gemspec"), "")
    end
  end

  def test_it_answers_the_version_needs_yml_lists
    checkout do |_, ext|
      needs = FerroStdNeeds.new("ferro-bytes", ext, installed: Installed.new)

      assert_equal "0.2.0", needs.version("ferro-rb_sys")
    end
  end

  def test_a_needed_gem_beside_the_gem_in_a_checkout_is_found_there_and_not_asked_for
    checkout do |gems, ext|
      rb_sys = beside(gems, "ferro-rb_sys")
      installed = Installed.new({ %w[ferro-rb_sys 0.2.0] => "/elsewhere" })

      assert_equal rb_sys, FerroStdNeeds.new("ferro-bytes", ext, installed:).dir("ferro-rb_sys")
      assert_empty installed.requests
    end
  end

  def test_an_installed_gem_finds_each_needed_gem_installed_at_the_version_needs_yml_lists
    checkout do |_, ext|
      installed = Installed.new({ %w[ferro-rb_sys 0.2.0] => "/gems/ferro-rb_sys-0.2.0" })

      assert_equal "/gems/ferro-rb_sys-0.2.0", FerroStdNeeds.new("ferro-bytes", ext, installed:).dir("ferro-rb_sys")
      assert_equal [["ferro-rb_sys", "= 0.2.0"]], installed.requests
    end
  end

  # An installed gem's folder is in a folder of installed gems, where a
  # folder of the needed gem's short name may be anything else.
  def test_a_folder_of_the_short_name_without_the_gemspec_is_not_taken_for_the_gem
    checkout do |gems, ext|
      FileUtils.mkdir_p(File.join(gems, "rb_sys"))
      installed = Installed.new({ %w[ferro-rb_sys 0.2.0] => "/gems/ferro-rb_sys-0.2.0" })

      assert_equal "/gems/ferro-rb_sys-0.2.0", FerroStdNeeds.new("ferro-bytes", ext, installed:).dir("ferro-rb_sys")
    end
  end

  def test_a_needed_gem_neither_beside_nor_installed_at_its_version_says_what_to_install
    checkout do |_, ext|
      installed = Installed.new({ %w[ferro-rb_sys 0.1.0] => "/gems/ferro-rb_sys-0.1.0" })

      error = assert_raises(FerroStdNeeds::Missing) { FerroStdNeeds.new("ferro-bytes", ext, installed:).dir("ferro-rb_sys") }

      assert_includes error.message, "ferro-bytes builds with ferro-rb_sys 0.2.0"
      assert_includes error.message, "gem install ferro-rb_sys -v 0.2.0"
    end
  end

  def test_by_default_it_asks_rubygems
    checkout({ "ferro-no_such_gem" => "0.1.0" }) do |_, ext|
      error = assert_raises(FerroStdNeeds::Missing) { FerroStdNeeds.new("ferro-bytes", ext).dir("ferro-no_such_gem") }

      assert_includes error.message, "gem install ferro-no_such_gem -v 0.1.0"
    end
  end
end
