# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "ferro/tao"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tasks/class_lookups"
require "tasks/data_members"
require "tasks/desktop"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Tao")

# An event loop connects to the session's display, and on macOS tao makes
# the process an app in the Dock when the loop runs, so only the desktop
# tests, in test/desktop/, build one in the test process
# (docs/contributors/design/gate.md, "The tripwire").
Desktop.guard(Ferro::Tao::EventLoop.singleton_class, :new,
  "EventLoop.new connects to this session's display, and its loop makes the process an app on macOS")

# What the tao tests share.
module TaoSuite
  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The gem's lib directory, for child processes.
  LIB = File.join(ROOT, "lib")

  # The platform the extension was built for.
  PLATFORM = Ferro::Tao.const_get(:Native)::PLATFORM

  # A child runs outside Bundler: it needs only the gem's lib directory.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit, so a loop that never ends never outlives its
  # test.
  CHILD_LIMIT = 30

  # Runs +script+ in a fresh Ruby with the gem loaded, and returns what its
  # last expression writes as JSON to standard output, what it printed to
  # standard error, and its exit status. A process holds one event loop,
  # tao does not support a second (tao 0.38.0 src/event_loop.rs:69-72), and
  # EventLoop#run ends the process, so each loop runs in a child. The child
  # reads its program from standard input, since Ruby on Windows expands
  # the braces of a -e argument as a shell would
  # (gems/rfd/test/test_helper.rb, in_child).
  private def in_child(script)
    child = <<~RUBY
      require "ferro/tao"
      require "json"
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED, RbConfig.ruby, "-I", LIB, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      output = Thread.new { stdout.binmode.read }
      errors = Thread.new { stderr.read }
      timed_out = !thread.join(CHILD_LIMIT)
      Process.kill(:KILL, thread.pid) if timed_out
      answer = output.value
      messages = errors.value
      flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{messages}" if timed_out
      [answer.empty? ? nil : JSON.parse(answer), messages, thread.value]
    end
  end

  # Runs +script+ in a child, as in_child, and returns its answer, failing
  # the test if the child failed.
  private def answer_of(script)
    answer, messages, status = in_child(script)
    raise "the child Ruby failed: #{messages}" unless status.success?

    answer
  end
end
