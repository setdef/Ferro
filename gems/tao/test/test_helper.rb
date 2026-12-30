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
require "yaml"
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

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_tao", "needs.yml")).keys
    .map { |name| name.sub("-", "/") }.freeze

  # The gem's lib directory, and those of the gems it requires, for child
  # processes.
  LIBS = [
    File.join(ROOT, "lib"),
    *NEEDED_FEATURES.map { |feature| File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last) },
  ].freeze

  # The lib directory of the gem whose feature is +feature+, as
  # <tt>ferro/std</tt>.
  def self.lib_of(feature)
    LIBS.fetch(NEEDED_FEATURES.index(feature) + 1)
  end

  # The folder the extension and tao's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "tao"), "ferro_tao", $LOAD_PATH.resolve_feature_path("ferro/tao/ferro_tao"))

  # The file name of tao's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_tao_dylib\.(?:so|dylib|dll)\z/

  # The file name of tao's shared library, as the build copied it beside the
  # extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of tao in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find tao's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # The platform the extension was built for.
  PLATFORM = Ferro::Tao.const_get(:Native)::PLATFORM

  # A child runs outside Bundler: it needs only the gems' lib directories.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # Load paths a child needs from the bundle: Fiddle, which the macOS tests
  # reach AppKit with, is a bundled gem in Ruby 4.0, not a default one, so an
  # unbundled child finds it only if told where.
  BUNDLED_PATHS = %w[fiddle].flat_map { |name| Gem.loaded_specs[name]&.full_require_paths || [] }.freeze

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
  private def in_child(script, env = {})
    child = <<~RUBY
      require "ferro/tao"
      require "json"
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    Open3.popen3(UNBUNDLED.merge(env), RbConfig.ruby, *[*LIBS, *BUNDLED_PATHS].flat_map { |lib| ["-I", lib] }, "-") do |stdin, stdout, stderr, thread|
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
  private def answer_of(script, env = {})
    answer, messages, status = in_child(script, env)
    raise "the child Ruby failed: #{messages}" unless status.success?

    answer
  end

  # An X server of the suite's own, Xvfb on a display nobody else uses, so
  # that a test can press keys with xdotool and reach nothing of the
  # session's, whichever display server the session runs.
  module XServer
    # The programs a test on the server needs.
    PROGRAMS = %w[Xvfb xdotool].freeze

    class << self
      # Starts Xvfb, once, and answers why it cannot, or nil.
      def start
        return @missing if defined?(@missing)

        @missing = missing_reason
        launch unless @missing
        @missing
      end

      # The environment that makes a child's GTK, and so tao, connect to
      # the server over X11, even in a Wayland session.
      def env
        { "DISPLAY" => @display, "WAYLAND_DISPLAY" => nil, "GDK_BACKEND" => "x11" }
      end

      private def missing_reason
        return "needs Linux" unless TaoSuite::PLATFORM == :linux

        absent = PROGRAMS.reject do |program|
          ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, program)) }
        end
        absent.empty? ? nil : "needs #{absent.join(', ')}"
      end

      private def launch
        reader, writer = IO.pipe
        @pid = spawn("Xvfb", "-displayfd", writer.fileno.to_s, "-nolisten", "tcp", "-noreset",
          "-screen", "0", "640x480x24", writer => writer, :out => File::NULL, :err => File::NULL)
        writer.close
        number = reader.gets or raise "Xvfb did not report its display"
        reader.close
        @display = ":#{number.strip}"
        Minitest.after_run { stop }
      end

      private def stop
        Process.kill(:TERM, @pid)
        Process.wait(@pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end
    end
  end

  # Skips unless the suite's X server runs, and answers the environment
  # that points a child at it.
  private def x_server_env
    missing = XServer.start
    skip "the suite's X server #{missing}" if missing
    XServer.env
  end
end
