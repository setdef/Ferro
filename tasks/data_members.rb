# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "minitest"
require "objspace"

# Fails a gem's suite if a Data subclass the gem defines did not have its
# members resolved when the gem loaded
# (docs/contributors/design/translation.md, "Ractors").
#
# Ruby's struct.c copies the members of a Data class onto a subclass the
# first time anything reads them: Data.members writes <tt>__members__</tt>
# (rb_struct_s_members, struct_ivar_get) and the first Data#initialize with
# keywords writes <tt>__back_members__</tt> (struct_member_pos). Two Ractors
# that make the first instances of a subclass at once can read one half
# written, and Data#initialize raises TypeError, "corrupted struct"
# (setdef/Ferro#262; Ruby 4.1.0-preview1's struct.c, lines 39-57, 67-80 and
# 149-160, which Ruby 4.0.10's has at the same lines). So each gem's load
# makes both reads, on the main Ractor, for every Data subclass it defines.
#
# A Ruby master since 11f224ae61 (2026-11-22) keeps the members in a field
# that each subclass starts with, so reading them writes nothing, there is
# no race, and #unresolved finds nothing. The guard still matters on Ruby
# 4.0 and Ruby 4.1.0-preview1, which copy the members on the first read.
#
# A gem's test helper requires this after the gem and calls DataMembers.watch.
# The suite then holds a test that fails for each subclass the load left
# out. It reads the class, not a race of Ractors, since a race loses by
# chance, and on some Rubies never (setdef/Ferro#262).
module DataMembers
  class << self
    # The Data subclasses whose names begin with +namespace+ and "::", in
    # the order Ruby lists them.
    def subclasses(namespace, root = ::Data)
      root.subclasses.flat_map do |klass|
        named = klass.name&.start_with?("#{namespace}::") ? [klass] : []
        subclasses(namespace, klass) + named
      end
    end

    # Reads the members of +klass+ as the first Data.new of each does:
    # Data.members, and Data#initialize with every member as a keyword.
    # Data's own #initialize, so that a subclass's own is not called.
    def read(klass)
      initialize = ::Data.instance_method(:initialize)
      initialize.bind_call(klass.allocate, **klass.members.to_h { |name| [name, nil] })
    end

    # The names of the subclasses for which reading the members writes
    # something, as the shape of a class (the ivars it holds) says. Reading
    # makes the write that a Ractor would, on the main Ractor.
    def unresolved(namespace)
      subclasses(namespace).select do |klass|
        before = shape(klass)
        read(klass)
        shape(klass) != before
      end.map(&:name)
    end

    # Adds to the running suite, as the class DataMembers::Check, the test
    # of +namespace+'s Data subclasses: +namespace+ is the gem's module path
    # ("Ferro::UsageLib"). Call it once the gem is loaded and before any
    # test runs, since a test that makes the first instance of a subclass
    # resolves it.
    def watch(namespace)
      unresolved = unresolved(namespace)
      check = Class.new(Minitest::Test) do
        # Fails for each subclass whose members the gem's load did not resolve.
        define_method(:test_each_data_subclass_has_its_members_resolved_when_the_gem_loads) do
          assert_empty unresolved, "Data subclasses whose members were not read when the gem loaded: " \
            "#{unresolved.join(', ')}. Read them in the gem's load " \
            "(docs/contributors/design/translation.md, \"Ractors\")."
        end
      end
      const_set(:Check, check)
    end

    # The shape ObjectSpace.dump reports for +klass+, which changes with
    # each ivar Ruby writes onto it.
    private def shape(klass)
      JSON.parse(ObjectSpace.dump(klass)).fetch("shape_id")
    end
  end
end
