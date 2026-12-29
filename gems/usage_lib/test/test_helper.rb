# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/usage_lib"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "yaml"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::UsageLib")

# What the usage tests share.
module UsageSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's test fixtures.
  FIXTURES = File.join(ROOT, "test", "fixtures")

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_usage_lib", "needs.yml")).keys
    .map { |name| name.sub("-", "/") }.freeze

  # The gem's lib directory, and those of the gems it requires at exact
  # versions, which it loads first, for child processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *NEEDED_FEATURES.map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # The lib directory of the gem whose feature is +feature+, as
  # <tt>ferro/std</tt>.
  def self.lib_of(feature)
    LIBS.fetch(NEEDED_FEATURES.index(feature) + 1)
  end

  # The folder the extension loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "usage_lib"), "ferro_usage_lib",
      $LOAD_PATH.resolve_feature_path("ferro/usage_lib/ferro_usage_lib"))

  # The name of usage-lib's shared library as the gem carries it, which Cargo
  # gives a path package's dylib on each system.
  def self.dylib
    "#{'lib' unless Gem.win_platform?}ferro_usage_lib_dylib.#{RbConfig::CONFIG['SOEXT']}"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find usage-lib's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # The -I arguments that put LIBS on a child's load path.
  INCLUDES = LIBS.flat_map { |lib| ["-I", lib] }.freeze

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  U = Ferro::UsageLib

  # Where the named subclasses of a subclass test live, so that each has a
  # name of its own, as a subclass in a program does.
  module Subclassed
  end

  # Two subclasses of +klass+, one named and one anonymous, which the
  # constructors' tests call a class method on (the translation table's
  # rows for a class method on a subclass).
  private def subclasses_of(klass)
    named = Class.new(klass)
    Subclassed.const_set(:"Sub#{Subclassed.constants.size}", named)
    [named, Class.new(klass)]
  end

  # The spec in +kdl+, which must read.
  private def spec(kdl)
    U::Spec.from_str(kdl)
  end

  # Makes the call +call+ on another thread, and answers how many pieces of
  # work it started with Ruby's global VM lock released, and its value.
  #
  # The work is held where it runs without the lock until this thread,
  # which sees the work start and then lets it go on, has run. This
  # thread can run meanwhile only if the work released the lock; work that
  # held it would keep this thread from ever running, so the test would
  # not end until the watchdog ended it (TestWatchdog). No pass condition
  # reads a clock, so a slow or a loaded machine cannot fail it. Counting
  # the wakes of a thread that sleeps a little at a time did: a call that
  # releases the lock does not promise the thread a turn at once (from
  # Ruby 4.0.6 on, a thread back from a short blocking region takes the
  # lock straight back when the thread it woke has not started yet,
  # thread_pthread.c:846-867 and :1055-1066 at v4.0.9), and a call's share
  # without the lock varies with the machine.
  #
  # The hooks, Native.gvl_releases and Native.gvl_hold, exist only in the
  # repository's build (the test-hooks feature,
  # .agents/skills/bind-crate/SKILL.md, Test hooks); the packaged gem has
  # none.
  private def releases_during(&call)
    native = U.const_get(:Native)
    before = native.__send__(:gvl_releases)
    native.__send__(:gvl_hold, true)
    worker = Thread.new(&call)
    Thread.pass while native.__send__(:gvl_releases) == before && worker.alive?
    native.__send__(:gvl_hold, false)
    value = worker.value
    [native.__send__(:gvl_releases) - before, value]
  ensure
    native.__send__(:gvl_hold, false)
  end

  # Asserts that +call+ ran with the lock released, and answers its value.
  private def assert_released(message = nil, &call)
    released, value = releases_during(&call)

    assert_predicate released, :positive?, message || "the call kept the global VM lock"
    value
  end

  # The value of +script+, which sends objects to another Ractor. On
  # Windows it runs in a child process, because of the Ruby 4.0 barrier bug
  # that docs/contributors/design/translation.md describes ("Ruby 4.0's
  # Ractor barrier on Windows"); elsewhere it runs in this process.
  private def run_ractor_script(script)
    return in_child(script) if Gem.win_platform?

    experimental = Warning[:experimental]
    Warning[:experimental] = false
    # A fresh binding each time, so one script's locals are not another's
    # outer variables, which a Ractor's block may not touch.
    JSON.parse(JSON.generate(eval(script, Object.new.instance_eval { binding })))
  ensure
    Warning[:experimental] = experimental unless Gem.win_platform?
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns the
  # value its last expression writes as JSON to standard output. A child still
  # running after CHILD_LIMIT seconds is killed and the test fails, so a
  # deadlock fails rather than hangs.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would, the braces of a double-quoted argument
  # included (<tt>w32_cmdvector</tt> and <tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1597-1615</tt> and <tt>1685-1859</tt>, through
  # <tt>ruby_brace_expand</tt>, <tt>dir.c:3194-3250</tt>). The KDL blocks
  # of a script that holds a whole spec expand into hundreds of millions
  # of patterns, which the child globs one by one before it runs a line.
  private def in_child(script)
    child = <<~RUBY
      require "ferro/usage_lib"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED, RbConfig.ruby, *INCLUDES, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(CHILD_LIMIT)
      Process.kill(:KILL, thread.pid) if timed_out
      # Both readers end at the end of the child's pipes, which the child's
      # exit or kill closes. popen3 closes the pipes when this block ends,
      # under a reader that has not read to the end, and Ruby reports that
      # reader's IOError, so each is joined on every way out.
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{messages}" if timed_out
      raise "the child Ruby failed: #{messages}" unless thread.value.success?

      JSON.parse(answer)
    end
  end

  # +text+ with the indentation of its least indented line removed, as
  # insta's inline snapshots compare, which the crate's tests use.
  private def dedent(text)
    lines = text.lines
    indent = lines.reject { |line| line.strip.empty? }.map { |line| line[/\A */].size }.min || 0
    lines.map { |line| line.strip.empty? ? "\n" : line[indent..] }.join
  end
end

# The toolchain every Ferro gem builds with, as ferro-std holds it.
require File.join(File.dirname(UsageSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")
