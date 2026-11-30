# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

# Dialogs wait for a person, so most of these tests drive what runs
# without one: the builders, read back through rfd's own Debug text, the
# values, and the refusals. The few that open a real dialog close it
# themselves (test_linux_dialogs.rb, test_macos_dialogs.rb).
module RfdSuite
  # The platform the extension was built for, as rfd's cfg decides it.
  PLATFORM = Ferro::Rfd.const_get(:PLATFORM)

  # The gem's lib directory, for child processes.
  LIB = File.expand_path("../lib", __dir__)

  # The Cargo features the extension was built with
  # (doc/contributors/design/gems/rfd.md, "Backends and Cargo features").
  FEATURES = Ferro::Rfd::FEATURES

  # Whether rfd's XDG desktop portal backend serves this build: Linux, with
  # neither GTK backend chosen at install (rfd src/backend.rs:8-22).
  PORTAL = PLATFORM == :linux && !FEATURES.intersect?(%w[gtk3 gtk4])

  # Whether rfd's GTK3 backend serves this build.
  GTK3 = PLATFORM == :linux && FEATURES.include?("gtk3")

  # Whether this build's rfd reads through a Wayland window and display:
  # the portal built with wayland (doc/contributors/design/gems/rfd.md, "Wayland").
  READS_WAYLAND = PORTAL && FEATURES.include?("wayland")

  private def skip_unless_platform(platform)
    skip "#{platform} only; this extension was built for #{PLATFORM}" unless PLATFORM == platform
  end

  private def skip_unless_portal
    skip "rfd's XDG portal backend only; this extension was built with #{FEATURES.inspect}" unless PORTAL
  end

  # Runs the block where a terminal method the gem failed to refuse still
  # opens no dialog: on macOS on a Ruby thread with no running app, where
  # rfd's own refusal fires first; elsewhere here, for async terminal
  # methods only, which start nothing until their Future is polled.
  # rfd's GTK backends start a dialog as its future is made
  # (src/backend/gtk3/gtk_future.rs:54-65, src/backend/gtk4.rs:61-72), so
  # with either built the test skips. Returns the block's value; a failed
  # assertion inside fails the test.
  private def where_no_dialog_opens(&block)
    skip "rfd's GTK backends open an async dialog as its future is made" if PLATFORM == :linux && !PORTAL
    (PLATFORM == :macos) ? Thread.new(&block).value : block.call
  end

  # A parent window for set_parent: anything that answers window_handle
  # and display_handle.
  Parent = Data.define(:window_handle, :display_handle)

  # A child runs outside Bundler: it needs only the gem's lib directory and
  # Ruby's own libraries, so a test may give it a PATH without git.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # Load paths a child needs from the bundle: Fiddle, which the macOS
  # dialog tests use to close real panels, is a bundled gem in Ruby 4.0,
  # not a default one, so an unbundled child finds it only if told where.
  BUNDLED_PATHS = %w[fiddle].flat_map { |name| Gem.loaded_specs[name]&.full_require_paths || [] }.freeze

  # Defines WhileRaising in a child: an exception that runs a block from
  # its own #backtrace, and keeps what the block returned. Ruby asks an
  # exception for its backtrace while raising it, with the thread marked
  # as raising (setup_exception, eval.c:542-543, and rb_get_backtrace,
  # error.c:1929, at v4.0.9), and a thread so marked runs no interrupts
  # (thread.c:2625), so one the block makes pending stays pending.
  # rb_thread_call_without_gvl2 skips its work while any interrupt is
  # pending (thread.c:320-327), so a gem built on it would give up and
  # run the work with the GVL held, stalling every other thread. The child keeps
  # Ruby's raising state out of the test run.
  WHILE_RAISING = <<~RUBY
    class WhileRaising < StandardError
      attr_reader :value

      def self.run(&block)
        raise new(&block)
      rescue WhileRaising => e
        e.value
      end

      def initialize(&block)
        super("raising")
        @block = block
      end

      def backtrace
        block, @block = @block, nil
        @value = block.call if block
        super
      end
    end
  RUBY

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit, so a dialog left open never outlives the test.
  CHILD_LIMIT = 30

  # Runs +script+ in a fresh Ruby with the gem loaded, with +env+ added to
  # its environment, and returns the value its last expression writes as JSON to
  # standard output, and what it printed to standard error. A dialog test
  # runs in a child, so whatever it leaves queued on the platform's event
  # loop dies with it; a child still running after CHILD_LIMIT seconds is
  # killed and the test fails.
  #
  # The child reads its program from standard input, not from <tt>-e</tt>.
  # Ruby on Windows expands the wildcards and braces in its command-line
  # arguments as a shell would, the braces of a double-quoted argument
  # included (<tt>w32_cmdvector</tt> and <tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1597-1615</tt> and <tt>1685-1859</tt>, through
  # <tt>ruby_brace_expand</tt>, <tt>dir.c:3194-3250</tt>), so a script
  # that holds comma-separated braces would expand into patterns before
  # it ran a line.
  private def in_child(script, env = {})
    child = <<~RUBY
      require "ferro/rfd"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED.merge(env), RbConfig.ruby, "-I", LIB, *BUNDLED_PATHS.flat_map { |path| ["-I", path] }, "-") do |stdin, stdout, stderr, thread|
      stdin.binmode.write(child)
      stdin.close
      # When a killed child fails the test, popen3 closes standard output
      # under this reader, which raises IOError; the test fails on the
      # kill, so the reader stays quiet.
      output = Thread.new { stdout.binmode.read }
      output.report_on_exception = false
      errors = Thread.new { stderr.read }
      unless thread.join(CHILD_LIMIT)
        Process.kill(:KILL, thread.pid)
        flunk "the child Ruby ran past #{CHILD_LIMIT} s and was killed: #{errors.value}"
      end
      raise "the child Ruby failed: #{errors.value}" unless thread.value.success?

      [JSON.parse(output.value), errors.value]
    end
  end
end
