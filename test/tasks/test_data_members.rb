# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require "tasks/data_members"

# Tests DataMembers (docs/contributors/design/translation.md, "Ractors"):
# which Data subclasses it finds, that it tells a subclass whose members
# were read from one whose were not, and that a gem's suite fails for the
# second kind and races Ractors at the first.
class TestDataMembers < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Where the classes of this file's tests live, so each has a name.
  module Fixture
    Base = Data.define(:a, :b)
    Direct = Data.define(:a)
  end

  # A named subclass outside Fixture's namespace.
  Outside = Class.new(Data.define(:a))

  # A class that a test makes fresh, since reading its members is a
  # change that only a first read makes.
  private def fresh_subclass(name)
    Fixture.const_set(name, Class.new(Fixture::Base))
  end

  def test_the_subclasses_of_a_namespace_are_found_at_any_depth_and_by_name_only
    first = fresh_subclass(:FoundFirst)
    second = Fixture.const_set(:FoundSecond, Class.new(first))
    found = DataMembers.subclasses(Fixture.name)

    assert_includes found, first
    assert_includes found, second
    assert_includes found, Fixture::Direct
    refute_includes found, Outside
    refute_includes DataMembers.subclasses("#{Fixture.name}::Nothing"), first
  end

  def test_a_subclass_is_unresolved_until_its_members_are_read
    klass = fresh_subclass(:ReadLater)

    assert_includes DataMembers.unresolved(Fixture.name), klass.name
    refute_includes DataMembers.unresolved(Fixture.name), klass.name
  end

  def test_reading_a_subclass_does_not_call_its_own_initialize
    klass = fresh_subclass(:OwnInitialize)
    klass.class_eval { def initialize(**) = raise("called") }

    DataMembers.read(klass)
  end

  # A gem in a folder of its own, which defines a Data subclass and reads
  # its members when it loads only if +resolved+ says so.
  private def with_gem(resolved:)
    Dir.mktmpdir("ferro-data-members") do |dir|
      File.write(File.join(dir, "fixture_gem.rb"), <<~RUBY)
        module Ferro
          module FixtureGem
            Point = Class.new(Data.define(:x, :y))
          end
        end
        #{resolved ? "require 'tasks/data_members'; DataMembers.read(Ferro::FixtureGem::Point)" : ''}
      RUBY
      yield dir
    end
  end

  private def run_suite(dir)
    script = <<~RUBY
      $LOAD_PATH.unshift(#{ROOT.dump}, #{dir.dump})
      require "fixture_gem"
      require "tasks/data_members"
      require "minitest/autorun"
      DataMembers.watch("Ferro::FixtureGem", require: "fixture_gem", lib: #{dir.dump}, processes: 2)
    RUBY
    Open3.capture2e(RbConfig.ruby, "-e", script, "--", "--seed", "1", chdir: ROOT)
  end

  def test_a_suite_fails_naming_a_subclass_a_gem_left_unresolved
    with_gem(resolved: false) do |dir|
      output, status = run_suite(dir)

      refute_predicate status, :success?, output
      assert_includes output, "not read when the gem loaded: Ferro::FixtureGem::Point"
    end
  end

  def test_a_suite_passes_when_the_gem_read_its_subclasses_and_races_ractors_at_them
    with_gem(resolved: true) do |dir|
      output, status = run_suite(dir)

      assert_predicate status, :success?, output
      assert_includes output, "2 runs, 4 assertions, 0 failures"
    end
  end

  def test_a_suite_of_a_gem_with_no_subclasses_holds_only_the_members_test
    Dir.mktmpdir("ferro-data-members") do |dir|
      File.write(File.join(dir, "fixture_gem.rb"), "module Ferro; module FixtureGem; end; end\n")
      output, status = run_suite(dir)

      assert_predicate status, :success?, output
      assert_includes output, "1 runs, 2 assertions, 0 failures"
    end
  end

  def test_a_race_reports_a_child_that_cannot_load_the_gem
    errors = DataMembers.race("Ferro::FixtureGem", "no_such_gem", ROOT, 2)

    assert_equal 2, errors.size
    assert_match(/the child Ruby ended with .*cannot load such file -- no_such_gem/m, errors.first.first)
  end
end
