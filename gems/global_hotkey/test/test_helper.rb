# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "ferro/global_hotkey"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "yaml"
require "tasks/desktop"
require "tasks/class_lookups"
require "tasks/data_members"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::GlobalHotkey")

# A manager registers its hotkeys with the session on macOS and Windows,
# so only the desktop tests, in test/desktop/, make one in the test process
# (docs/contributors/design/gate.md, "The tripwire").
Desktop.guard(Ferro::GlobalHotkey::GlobalHotKeyManager.singleton_class, :new,
  "GlobalHotKeyManager.new makes a manager that registers hotkeys with this session")

# A registered hotkey belongs to the whole desktop while it is registered,
# and an event needs a key press, so these tests take care with both:
#
# - They register only combinations nobody uses, Control, Alt, Shift,
#   and Meta with F17, F18, F19, or F24, and always unregister them.
# - On Linux, everything that talks to X runs against a private Xvfb
#   server the suite starts (HotkeySuite::XServer), never the desktop's
#   display, so keys xdotool presses and keymap changes reach nothing of
#   the user's.
# - global-hotkey's event handler is set once per process, so the tests
#   that deliver events run in child processes (HotkeySuite#in_child).
module HotkeySuite
  # The platform the extension was built for, as global-hotkey's cfg
  # decides.
  PLATFORM = Ferro::GlobalHotkey.const_get(:PLATFORM)

  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_global_hotkey", "needs.yml")).keys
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

  # The folder the extension and global-hotkey's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "global_hotkey"), "ferro_global_hotkey",
      $LOAD_PATH.resolve_feature_path("ferro/global_hotkey/ferro_global_hotkey"))

  # The file name of global-hotkey's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_global_hotkey_dylib\.(?:so|dylib|dll)\z/

  # The file name of global-hotkey's shared library, as the build copied it
  # beside the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of global-hotkey in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find global-hotkey's shared library whatever the child
  # loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # A child runs outside Bundler: it needs only the gems' lib directories and
  # Ruby's own libraries.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # Load paths a child needs from the bundle: Fiddle, which the Windows
  # tests use to press keys and pump messages, is a bundled gem in Ruby 4.0.
  BUNDLED_PATHS = %w[fiddle].flat_map { |name| Gem.loaded_specs[name]&.full_require_paths || [] }.freeze

  # How long a child may run before it is killed, in seconds: well under
  # the watchdog's limit.
  CHILD_LIMIT = 40

  GlobalHotkey = Ferro::GlobalHotkey
  Hotkey = Ferro::GlobalHotkey::Hotkey

  # Defines WhileRaising in a child: an exception that runs a block from
  # its own #backtrace, and keeps what the block returned. Ruby asks an
  # exception for its backtrace while raising it, with the thread marked
  # as raising (setup_exception, eval.c:542-543, and rb_get_backtrace,
  # error.c:1929, at v4.0.9), and a thread so marked runs no interrupts
  # (thread.c:2625), so one the block makes pending stays pending.
  # rb_thread_call_without_gvl2 skips its work while any interrupt is
  # pending (thread.c:320-327), so a gem built on it would poll the
  # channel with the GVL held, in a loop, stalling every other thread. The block must
  # not raise: an exception raised there becomes a fatal jump that the
  # outer raise drops (eval.c:542, :561, :612-615), so it reads the
  # native wait's tagged result rather than calling recv, which raises on
  # a timeout. The child keeps Ruby's raising state out of the test run.
  # ferro-rfd's test_helper.rb has the same class.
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

  # One manager for a test class, and the hotkeys its tests register with
  # it, which each test unregisters afterward. Ruby frees a test's manager
  # only when the garbage collector runs, and a manager that lives on holds
  # its hotkeys, so the class makes one.
  module RegisteringTests
    def self.included(base)
      base.extend(ClassMethods)
    end

    # What a class that includes the module gains.
    module ClassMethods
      # The class's manager.
      def manager
        @manager ||= GlobalHotkey::GlobalHotKeyManager.new
      end
    end

    def setup
      super
      @manager = self.class.manager
      @registered = []
    end

    def teardown
      @registered.each do |hotkey|
        @manager.unregister(hotkey)
      rescue GlobalHotkey::Error
        nil
      end
      super
    end

    private def register(hotkey)
      @manager.register(hotkey).tap { @registered << hotkey }
    end
  end

  # A hotkey nobody uses: Control, Alt, Shift, and Meta with +key+.
  private def unusual(key = Hotkey::Code::F19)
    mods = Hotkey::Modifiers
    Hotkey::HotKey.new(mods::CONTROL | mods::ALT | mods::SHIFT | mods::META, key)
  end

  # Names a deprecated constant quietly, since the tests run under -w.
  private def quietly
    deprecated = Warning[:deprecated]
    Warning[:deprecated] = false
    yield
  ensure
    Warning[:deprecated] = deprecated
  end

  # Runs +script+ in a fresh Ruby with the gem loaded, with +env+ added to
  # its environment, and returns the value its last expression writes as JSON to
  # standard output, and what it printed to standard error. A child still
  # running after CHILD_LIMIT seconds is killed and the test fails.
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
      require "ferro/global_hotkey"
      require "json"
      Warning[:experimental] = false
      value = eval(#{script.dump}, TOPLEVEL_BINDING)
      $stdout.binmode.write(JSON.generate(value))
    RUBY
    paths = [*LIBS, *BUNDLED_PATHS].flat_map { |path| ["-I", path] }
    Open3.popen3(UNBUNDLED.merge(env), RbConfig.ruby, *paths, "-") do |stdin, stdout, stderr, thread|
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

      [JSON.parse(answer), messages]
    end
  end

  # A private X server for the Linux tests: Xvfb on a display of its own,
  # with F17 to F19 and F24 mapped to spare keycodes, since Xvfb's default
  # keymap stops at F12. It needs Xvfb and xmodmap, and the tests that
  # press keys on it need xdotool too. Only the Linux tests start it.
  module XServer
    # The programs the server needs.
    PROGRAMS = %w[Xvfb xmodmap].freeze

    # The program that presses keys on the server, which only the tests
    # that press keys need.
    PRESSER = "xdotool"

    # The keys the tests register, which the server's keymap gains.
    KEYS = %w[F17 F18 F19 F24].freeze

    class << self
      # Starts Xvfb, once, and returns why it cannot, or nil.
      def start
        return @missing if defined?(@missing)

        @missing = missing_reason
        launch unless @missing
        @missing
      end

      # Why keys cannot be pressed on the server, or nil.
      def missing_presser
        "needs #{PRESSER}" unless which(PRESSER)
      end

      # The private server's display, such as <tt>:3</tt>.
      attr_reader :display

      # The private server's process id, for a test that stops and
      # resumes it.
      attr_reader :pid

      # The environment that points a program at the private server.
      def env
        { "DISPLAY" => display, "WAYLAND_DISPLAY" => nil }
      end

      # Runs +arguments+ against the private server and returns its
      # standard output.
      def run(*arguments)
        output, status = Open3.capture2e(env, *arguments)
        raise "#{arguments.join(' ')} failed: #{output}" unless status.success?

        output
      end

      private def missing_reason
        absent = PROGRAMS.reject { |program| which(program) }
        absent.empty? ? nil : "needs #{absent.join(', ')}"
      end

      private def which(program)
        ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, program)) }
      end

      private def launch
        reader, writer = IO.pipe
        # -noreset keeps the keymap when the last client disconnects, which
        # would otherwise reset the server.
        @pid = spawn("Xvfb", "-displayfd", writer.fileno.to_s, "-nolisten", "tcp", "-noreset",
          "-screen", "0", "640x480x24", writer => writer, :out => File::NULL, :err => File::NULL)
        writer.close
        number = reader.gets or raise "Xvfb did not report its display"
        reader.close
        @display = ":#{number.strip}"
        map_keys
        Minitest.after_run { stop }
      end

      # Gives each of KEYS one of the keycodes the keymap leaves empty.
      private def map_keys
        spare = run("xmodmap", "-pke").lines.filter_map { |line| line[/\Akeycode\s+(\d+) =\s*\z/, 1] }
          .map { |code| Integer(code) }.select { |code| code >= 9 }
        raise "the private X server has too few spare keycodes" if spare.size < KEYS.size

        KEYS.zip(spare).each { |key, code| run("xmodmap", "-e", "keycode #{code} = #{key}") }
      end

      private def stop
        Process.kill(:TERM, @pid)
        Process.wait(@pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end
    end
  end

  # Starts the private X server and points this process at it, so a manager
  # made here grabs keys on that server. Fails the test, naming the program,
  # when the machine lacks Xvfb or xmodmap or, when the test will +press+
  # keys, xdotool: Linux's setup installs them
  # (docs/contributors/design/setup.md, "Linux packages without root"), so a
  # missing one is a broken setup, which a skip would hide.
  private def require_x_server(press: false)
    missing = XServer.start
    missing ||= XServer.missing_presser if press
    flunk "the private X server #{missing}" if missing
    ENV["DISPLAY"] = XServer.display
  end
end
