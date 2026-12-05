# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "etc"
require "minitest"
require "zlib"

# One of several processes that run a suite's tests between them, each
# test in exactly one (docs/contributors/design/gate.md, "Checks that run
# beside the others").
#
# The tooling's tests run one at a time, and the pre-push hook waits for
# them on every push, so the hook starts several processes, each given
# FERRO_TEST_SHARD=INDEX/COUNT, and each runs every COUNT-th test of each
# class. Splitting by test rather than by file spreads a slow file's tests
# over the processes. A process without the variable runs every test.
#
# The tooling's test task loads it and calls TestShard.install before
# Minitest runs (Minitest::TestTask#test_prelude).
class TestShard
  # The variable that names a process's shard.
  VARIABLE = "FERRO_TEST_SHARD"

  # The processors each shard the pre-push hook starts can count on. A
  # shard is one Ruby process that runs its tests one at a time, waiting
  # on the processes some of them start, and the hook's two runs, on each
  # Ruby, start their shards at once, so two processors a shard fill the
  # machine.
  PROCESSORS_EACH = 2

  # The most shards one run starts. Every shard loads the whole suite, and
  # some classes load the Rakefile in a child once a process, a cost that
  # more shards repeat and never split.
  MOST = 8

  # How many shards one of the pre-push hook's runs splits the tooling's
  # tests among, on a machine with +processors+ processors.
  def self.beside(processors = Etc.nprocessors)
    (processors / PROCESSORS_EACH).clamp(1, MOST)
  end

  # Has this process run only the shard +env+ names, if it names one, and
  # takes the variable out of +env+, so that a suite a test runs in a
  # process of its own runs whole.
  def self.install(env = ENV)
    parse(env.delete(VARIABLE))&.install
  end

  # The shard +text+ names, as INDEX/COUNT with INDEX from 0, or +nil+ for
  # none. Raises ArgumentError for any other text.
  def self.parse(text)
    return nil if text.to_s.empty?

    match = %r{\A(\d+)/(\d+)\z}.match(text)
    raise ArgumentError, "#{VARIABLE} is #{text.inspect}, not INDEX/COUNT" unless match

    new(Integer(match[1], 10), Integer(match[2], 10))
  end

  # Which shard this is, from 0.
  attr_reader :index

  # How many shards share the tests.
  attr_reader :count

  # [index] Which shard this is, from 0 to count - 1.
  # [count] How many shards share the tests.
  def initialize(index, count)
    raise ArgumentError, "shard #{index} of #{count} does not exist" unless count.positive? && (0...count).cover?(index)

    @index = index
    @count = count
  end

  # Has every test of +test_class+ run in one shard: for a class whose
  # tests share a setup that costs more than they do, made once in each
  # process that runs any of them, such as a child process that loads the
  # Rakefile, which takes seconds on Windows.
  def self.whole(test_class)
    whole_classes << test_class.name
  end

  # The names of the classes #whole was given.
  def self.whole_classes
    @whole_classes ||= []
  end

  # The methods of +methods+, a class's tests, that this shard runs, in
  # their order there: every count-th of them by name, from a place the
  # class's name gives, so that classes with fewer tests than there are
  # shards do not all run in the first; or all of them in the shard at
  # that place, for a class given to TestShard.whole.
  def select(class_name, methods)
    offset = Zlib.crc32(class_name) % count
    return ((offset == index) ? methods : []) if TestShard.whole_classes.include?(class_name)

    mine = methods.sort.each_with_index.filter_map { |method, place| method if (place + offset) % count == index }
    methods & mine
  end

  # Has every Minitest::Test class run only this shard's tests.
  def install
    shard = self
    Minitest::Test.singleton_class.prepend(Module.new do
      define_method(:runnable_methods) { shard.select(name, super()) }
    end)
  end
end
