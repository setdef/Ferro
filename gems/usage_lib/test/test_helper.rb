# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/usage_lib"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tasks/class_lookups"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# What the usage tests share.
module UsageSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's test fixtures.
  FIXTURES = File.join(ROOT, "test", "fixtures")

  # The gem's lib directory, for child processes.
  LIB = File.join(ROOT, "lib")

  # A child runs outside Bundler: it needs only the gem's lib directory.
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

  # The value of +script+, which sends objects to another Ractor. On
  # Windows it runs in a child process, because of the Ruby 4.0 barrier bug
  # that docs/contributors/design/gems/arboard.md describes ("Ruby 4.0's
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
    Open3.popen3(UNBUNDLED, RbConfig.ruby, "-I", LIB, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      unless thread.join(CHILD_LIMIT)
        Process.kill(:KILL, thread.pid)
        flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{errors.value}"
      end
      raise "the child Ruby failed: #{errors.value}" unless thread.value.success?

      JSON.parse(output.value)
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
