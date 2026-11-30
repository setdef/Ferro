# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/doc_visibility"
require_relative "../../tasks/ferro_gems"

# Tests the check that a gem's RDoc lists nothing Ruby keeps from its
# callers (doc/contributors/design/gate.md, "Doc comments in sig/"): RDoc
# 8.1 runs over the files the gemspec gives it, as RubyGems runs it, and
# each method and attribute it lists is looked up in the loaded gem.
class TestDocVisibility < Minitest::Test
  GEMSPEC = <<~RUBY
    Gem::Specification.new do |spec|
      spec.name = "demo"
      spec.version = "0.1.0"
      spec.summary = "A demo"
      spec.authors = ["Nobody"]
      spec.files = Dir.glob("{lib,sig}/**/*", base: __dir__) + ["README.rdoc"]
      spec.require_paths = ["lib"]
      spec.rdoc_options = ["--main", "README.rdoc"]
      spec.extra_rdoc_files = ["README.rdoc"] + spec.files.grep(%r{\\Asig/.*\\.rbs\\z}).grep_v(%r{/internal\\.rbs\\z})
    end
  RUBY

  LIB = <<~RUBY
    # frozen_string_literal: true

    class Demo
      private_class_method :new

      def initialize(secret)
        @secret = secret
      end

      def self.build
        new(1)
      end

      def shown
        secret
      end

      protected attr_reader :rank

      private attr_reader :secret

      private def helper
      end
    end
  RUBY

  # Where each of Demo's private parts is declared: as RDoc 8.1 would
  # publish it, or where it leaves it unlisted.
  LEAKING = <<~RBS
    # A demo.
    class Demo
      # Builds one.
      def self.build: () -> Demo

      # Creates one.
      def initialize: (Integer secret) -> void

      # Shows it.
      def shown: () -> Integer

      # The rank.
      attr_reader rank: Integer

      # The secret.
      private attr_reader secret: Integer

      # Helps.
      private def helper: () -> nil

      # Exists only on another platform, so Ruby here does not define it.
      def elsewhere: () -> nil
    end
  RBS

  HIDING = <<~RBS
    # A demo.
    class Demo
      # Builds one.
      def self.build: () -> Demo

      # Shows it.
      def shown: () -> Integer

      # Helps.
      private def helper: () -> nil
    end
  RBS

  INTERNAL = <<~RBS
    class Demo
      def initialize: (Integer secret) -> void

      attr_reader rank: Integer

      attr_reader secret: Integer
    end
  RBS

  def test_each_listed_method_or_attribute_that_ruby_keeps_private_is_named
    with_gem(sig: LEAKING) do |dir|
      found = DocVisibility.violations(dir, requires: ["demo"])

      assert_equal [
        "Demo.new (lib/demo.rb): RDoc lists it as public, and Ruby makes it private",
        "Demo#rank (lib/demo.rb): RDoc lists it as public, and Ruby makes it protected",
        "Demo#secret (lib/demo.rb): RDoc lists it as public, and Ruby makes it private",
      ], found
    end
  end

  # RDoc 8.1 publishes +new+ for any +initialize+ it reads, and a private
  # or protected attribute in lib/, unless :nodoc: hides it. A declaration
  # in a file RDoc does not read, and a private one it hides, list
  # nothing; a method another platform alone defines is no concern here.
  def test_a_gem_whose_rdoc_lists_only_what_ruby_makes_public_passes
    with_gem(sig: HIDING, internal: INTERNAL, nodoc: true) do |dir|
      assert_empty DocVisibility.violations(dir, requires: ["demo"])
    end
  end

  def test_a_gem_that_fails_to_load_fails_the_check
    with_gem(sig: HIDING, internal: INTERNAL) do |dir|
      File.write(File.join(dir, "lib/demo.rb"), "raise 'broken'\n")

      error = assert_raises(RuntimeError) { DocVisibility.violations(dir, requires: ["demo"]) }
      assert_match(/broken/, error.message)
    end
  end

  # A misspelled name would leave the gem it meant checked, and the list
  # wrong.
  def test_each_gem_the_check_passes_over_exists
    assert_empty DocVisibility::NOT_YET - FERRO_GEMS.map(&:short_name)
  end

  private def with_gem(sig:, internal: nil, nodoc: false)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "lib"))
      FileUtils.mkdir_p(File.join(dir, "sig"))
      File.write(File.join(dir, "demo.gemspec"), GEMSPEC)
      File.write(File.join(dir, "README.rdoc"), "= Demo\n")
      lib = nodoc ? LIB.gsub(/^(  (?:def initialize\(secret\)|\w+ attr_reader :\w+))$/, '\\1 # :nodoc:') : LIB
      File.write(File.join(dir, "lib/demo.rb"), lib)
      File.write(File.join(dir, "sig/demo.rbs"), sig)
      File.write(File.join(dir, "sig/internal.rbs"), internal) if internal
      yield dir
    end
  end
end
