# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "json"
require "objspace"
require "open3"
require "rbconfig"
require "tmpdir"
require "tasks/data_members"

# Tests DataMembers (docs/contributors/design/translation.md, "Ractors"):
# which Data subclasses it finds, that it tells a subclass whose members
# were read from one whose were not, and that a gem's suite fails for the
# second kind.
class TestDataMembers < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Where the classes of this file's tests live, so each has a name.
  module Fixture
    Base = Data.define(:a, :b)
    Direct = Data.define(:a)
  end

  # Whether this Ruby copies the members of Data.define's class onto a
  # subclass the first time they are read, which shows as the subclass's
  # shape changing. Ruby 4.0 and 4.1.0-preview1 do. A Ruby master since
  # 11f224ae61 (2026-11-22) gives each subclass the members when the class
  # is made, so there is nothing to read and DataMembers finds nothing
  # unresolved. Found with a class of its own and without DataMembers, so a
  # fault in DataMembers cannot turn its tests into skips.
  COPIES_MEMBERS_ON_FIRST_READ = begin
    probe = Class.new(Data.define(:a))
    shape = -> { JSON.parse(ObjectSpace.dump(probe)).fetch("shape_id") }
    before = shape.call
    probe.members
    Data.instance_method(:initialize).bind_call(probe.allocate, a: nil)
    shape.call != before
  end

  private def skip_unless_members_are_copied_on_first_read
    skip "this Ruby gives each Data subclass its members when it is made, so reading them writes nothing" unless COPIES_MEMBERS_ON_FIRST_READ
  end

  private def skip_if_members_are_copied_on_first_read
    skip "this Ruby copies a Data subclass's members when they are first read" if COPIES_MEMBERS_ON_FIRST_READ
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
    skip_unless_members_are_copied_on_first_read
    klass = fresh_subclass(:ReadLater)

    assert_includes DataMembers.unresolved(Fixture.name), klass.name
    refute_includes DataMembers.unresolved(Fixture.name), klass.name
  end

  def test_a_subclass_is_never_unresolved_where_members_are_given_when_it_is_made
    skip_if_members_are_copied_on_first_read
    klass = fresh_subclass(:GivenAtCreation)

    refute_includes DataMembers.unresolved(Fixture.name), klass.name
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
      DataMembers.watch("Ferro::FixtureGem")
    RUBY
    Open3.capture2e(RbConfig.ruby, "-e", script, "--", "--seed", "1", chdir: ROOT)
  end

  def test_a_suite_passes_where_members_are_given_when_a_subclass_is_made_though_a_gem_read_none
    skip_if_members_are_copied_on_first_read
    with_gem(resolved: false) do |dir|
      output, status = run_suite(dir)

      assert_predicate status, :success?, output
      assert_includes output, "1 runs, 2 assertions, 0 failures"
    end
  end

  def test_a_suite_fails_naming_a_subclass_a_gem_left_unresolved
    skip_unless_members_are_copied_on_first_read
    with_gem(resolved: false) do |dir|
      output, status = run_suite(dir)

      refute_predicate status, :success?, output
      assert_includes output, "not read when the gem loaded: Ferro::FixtureGem::Point"
    end
  end

  def test_a_suite_passes_when_the_gem_read_its_subclasses
    with_gem(resolved: true) do |dir|
      output, status = run_suite(dir)

      assert_predicate status, :success?, output
      assert_includes output, "1 runs, 2 assertions, 0 failures"
    end
  end

  def test_a_suite_of_a_gem_with_no_subclasses_passes
    Dir.mktmpdir("ferro-data-members") do |dir|
      File.write(File.join(dir, "fixture_gem.rb"), "module Ferro; module FixtureGem; end; end\n")
      output, status = run_suite(dir)

      assert_predicate status, :success?, output
      assert_includes output, "1 runs, 2 assertions, 0 failures"
    end
  end
end
