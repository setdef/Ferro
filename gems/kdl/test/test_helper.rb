# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "ferro/kdl"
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
DataMembers.watch("Ferro::Kdl")

# What the kdl tests share: the kdl source the gem's Cargo.lock pins, whose
# own test cases are the answer key, the folder the extension loaded from,
# and a child Ruby for the Ractor tests on Windows and for calls that could
# end the process.
module KdlSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_kdl", "needs.yml")).keys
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
    .native_folder(File.join(ROOT, "lib", "ferro", "kdl"), "ferro_kdl",
      $LOAD_PATH.resolve_feature_path("ferro/kdl/ferro_kdl"))

  # The name of kdl's shared library as the gem carries it, which Cargo
  # gives a path package's dylib on each system.
  def self.dylib
    "#{'lib' unless Gem.win_platform?}ferro_kdl_dylib.#{RbConfig::CONFIG['SOEXT']}"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find kdl's shared library whatever the child loads.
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

  # Seconds a child Ruby may run before it is ended, so a child that hangs
  # fails its test instead of stopping the suite.
  CHILD_DEADLINE = 60

  Kdl = Ferro::Kdl
  KdlDocument = Ferro::Kdl::KdlDocument

  # The directory of the kdl crate Cargo unpacked to build this gem, at the
  # version its Cargo.lock pins, so the tests read kdl's own test cases at
  # the version the gem binds. Cargo unpacks every crate it builds under its
  # home's <tt>registry/src</tt>; this reads it there, offline, rather than
  # through cargo metadata, which wants every platform's crates.
  def self.crate_dir
    @crate_dir ||= begin
      # The lockfile locks kdl 4.7.1 too, for the v1 feature, which parses
      # KDL 1; the crate the gem binds is the newer.
      version = File.read(File.join(ROOT, "Cargo.lock")).scan(/^name = "kdl"\nversion = "([^"]+)"$/).flatten
        .max_by { |each| Gem::Version.new(each) }
      home = ENV.fetch("CARGO_HOME", File.join(Dir.home, ".cargo"))
      # A pattern treats backslashes as escapes, and a Windows CARGO_HOME
      # has them, so the home is the glob's base rather than its pattern.
      found = Dir.glob(File.join("registry", "src", "*", "kdl-#{version}"), base: home).first
      (found && File.join(home, found)) ||
        raise("kdl #{version} is not unpacked under #{home}; compile the gem first")
    end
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
  # wakes of a thread that sleeps a millisecond at a time did: a call
  # that releases the lock does not promise the thread a turn at once
  # (from Ruby 4.0.6 on, a thread back from a short blocking region takes
  # the lock straight back when the thread it woke has not started yet,
  # thread_pthread.c:846-867 and :1055-1066 at v4.0.9), and a call's
  # share without the lock varies with the machine.
  #
  # The hooks, Native.gvl_releases and Native.gvl_hold, exist only in the
  # repository's build (the test-hooks feature,
  # .agents/skills/bind-crate/SKILL.md, Test hooks); the packaged gem has
  # none.
  private def releases_during(&call)
    native = Kdl.const_get(:Native)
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

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns the
  # value its last expression writes as JSON to standard output.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would, the braces of a double-quoted argument
  # included (<tt>w32_cmdvector</tt> and <tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1597-1615</tt> and <tt>1685-1859</tt>, through
  # <tt>ruby_brace_expand</tt>, <tt>dir.c:3194-3250</tt>), so a script
  # that holds comma-separated braces would expand into patterns before
  # it ran a line.
  #
  # Given +cap+, the child first limits its address space to that many
  # bytes, so a test whose guard failed ends the child for want of memory
  # rather than growing until the machine has none. Linux enforces the
  # limit; macOS refuses to set one and Windows has none, so there the
  # child runs without it.
  private def in_child(script, deadline: CHILD_DEADLINE, cap: nil)
    limit = cap && <<~RUBY
      begin
        Process.setrlimit(Process::RLIMIT_AS, #{Integer(cap)})
      rescue NameError, NotImplementedError, Errno::EINVAL
        nil
      end
    RUBY
    output, errors, status = run_child(<<~RUBY, deadline)
      #{limit}
      require "ferro/kdl"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    raise "the child Ruby failed with #{status.inspect}: #{errors}" unless status.success?

    JSON.parse(output)
  end

  # Runs +program+ in a child Ruby and returns its output, its errors, and
  # its status, ending it with KILL after +deadline+ seconds.
  private def run_child(program, deadline)
    Open3.popen3(UNBUNDLED, RbConfig.ruby, *INCLUDES, "-") do |input, output, errors, waiter|
      readers = [output, errors].map { |stream| Thread.new { stream.read } }
      input.write(program)
      input.close
      unless waiter.join(deadline)
        Process.kill(:KILL, waiter.pid)
        [waiter, *readers].each(&:join)
        raise "the child Ruby did not finish within #{deadline} s"
      end
      [*readers.map(&:value), waiter.value]
    end
  end
end

# The toolchain every Ferro gem builds with, as ferro-std holds it.
require File.join(File.dirname(KdlSuite.lib_of("ferro/std")), "ext", "ferro_std", "toolchain")
