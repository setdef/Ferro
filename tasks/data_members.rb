# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "json"
require "minitest"
require "objspace"
require "open3"
require "rbconfig"

# Fails a gem's suite if a Data subclass the gem defines did not have its
# members resolved when the gem loaded, and runs Ractors at the gem's first
# instances (docs/contributors/design/translation.md, "Ractors").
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
# A gem's test helper requires this after the gem and calls DataMembers.watch.
# The suite then holds a test that fails for each subclass the load left
# out, and a test that races Ractors at the gem's subclasses in fresh Rubies.
module DataMembers
  # The Ractors that make the first instances at once.
  RACERS = 6

  # The fresh Rubies the race runs in: a race that Ruby 4.1.0-preview1 loses
  # in most processes, over the 300 subclasses of setdef/Ferro#262, loses in
  # some of these over one gem's.
  PROCESSES = 50

  # How long a child Ruby may run before it is killed, in seconds.
  CHILD_LIMIT = 60

  # The environment variables that make a child Ruby load Bundler's setup.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # The root of the repository, which holds this file's directory.
  ROOT = File.expand_path("..", __dir__)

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

    # Adds to the running suite, as the class DataMembers::Check, the tests
    # of +namespace+'s Data subclasses: +namespace+ is the gem's module path
    # ("Ferro::UsageLib"), +require+ the path that loads the gem, +lib+ its lib
    # directory for a child Ruby, and +processes+ how many fresh Rubies the
    # race runs in. Call it once the gem is loaded and before
    # any test runs, since a test that makes the first instance of a subclass
    # resolves it.
    def watch(namespace, require:, lib:, processes: PROCESSES)
      unresolved = unresolved(namespace)
      none = subclasses(namespace).empty?
      check = Class.new(Minitest::Test) do
        # Fails for each subclass whose members the gem's load did not resolve.
        define_method(:test_each_data_subclass_has_its_members_resolved_when_the_gem_loads) do
          assert_empty unresolved, "Data subclasses whose members were not read when the gem loaded: " \
            "#{unresolved.join(', ')}. Read them in the gem's load " \
            "(docs/contributors/design/translation.md, \"Ractors\")."
        end

        # Fails if Ractors that read the members at once raise.
        unless none
          define_method(:test_ractors_making_first_instances_together_raise_nothing) do
            failures = DataMembers.race(namespace, require, lib, processes)

            assert_empty failures, "In #{failures.size} of #{processes} fresh Rubies, Ractors that read the members " \
              "of the gem's Data subclasses at once failed: #{failures.flatten.tally}"
          end
        end
      end
      const_set(:Check, check)
    end

    # What each of +processes+ fresh Rubies, with the gem loaded, reports
    # of RACERS Ractors that read the members of every one of the gem's
    # Data subclasses at once: the errors raised, for each Ruby that had any.
    def race(namespace, require, lib, processes = PROCESSES)
      Array.new(processes) { race_once(namespace, require, lib) }.reject(&:empty?)
    end

    # The shape ObjectSpace.dump reports for +klass+, which changes with
    # each ivar Ruby writes onto it.
    private def shape(klass)
      JSON.parse(ObjectSpace.dump(klass)).fetch("shape_id")
    end

    # The errors the Ractors of one fresh Ruby raised, or a line saying how
    # it ended.
    private def race_once(namespace, require, lib)
      script = <<~RUBY
        require #{require.dump}
        require "tasks/data_members"
        require "json"
        # On Windows with Ruby 4.0 a collection that a Ractor starts never
        # ends, so the child turns collection off (test/tasks/test_class_lookups.rb).
        GC.disable
        Warning[:experimental] = false
        Thread.report_on_exception = false
        classes = DataMembers.subclasses(#{namespace.dump})
        racers = Array.new(#{RACERS}) do
          Ractor.new(classes) do |list|
            Ractor.receive
            list.each { |klass| DataMembers.read(klass) }
            nil
          end
        end
        racers.each { |racer| racer.send(:go) }
        errors = racers.map do |racer|
          racer.value
        rescue Exception => e # rubocop:disable Lint/RescueException
          "\#{(e.cause || e).class}: \#{(e.cause || e).message}"
        end
        $stdout.write(JSON.generate(errors.compact))
      RUBY
      output = errors = status = nil
      Open3.popen3(UNBUNDLED, RbConfig.ruby, "-I", lib, "-I", ROOT, "-") do |input, stdout, stderr, waiter|
        input.write(script)
        input.close
        out = Thread.new { stdout.read }
        err = Thread.new { stderr.read }
        Process.kill(:KILL, waiter.pid) unless waiter.join(CHILD_LIMIT)
        output = out.value
        errors = err.value
        status = waiter.value
      end
      return ["the child Ruby ended with #{status}: #{errors}"] unless status.success?

      JSON.parse(output)
    end
  end
end
