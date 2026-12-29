# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/rfd"
require "minitest/autorun"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require "yaml"
require "tasks/class_lookups"
require "tasks/data_members"
require "tasks/desktop"
require "tasks/memory_limit"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Rfd")

# GTK3's thread reads DISPLAY when it first runs, whenever the test that
# asked for a dialog has ended, so a process that opens no dialog starts
# without a display (test_platform.rb). The desktop tests keep theirs.
unless Desktop.allowed?
  ENV.delete("DISPLAY")
  ENV.delete("WAYLAND_DISPLAY")
end

# Dialogs wait for a person, so most of these tests drive what runs
# without one: the builders, read back through rfd's own Debug text, the
# values, and the refusals. The few that open a real dialog close it
# themselves (test_linux_dialogs.rb, test_macos_dialogs.rb).
module RfdSuite
  # The platform the extension was built for, as rfd's cfg decides it.
  PLATFORM = Ferro::Rfd.const_get(:PLATFORM)

  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_rfd", "needs.yml")).keys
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

  # The folder the extension and rfd's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "rfd"), "ferro_rfd", $LOAD_PATH.resolve_feature_path("ferro/rfd/ferro_rfd"))

  # The file name of rfd's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_rfd_dylib\.(?:so|dylib|dll)\z/

  # The file name of rfd's shared library, as the build copied it beside the
  # extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of rfd in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find rfd's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # The Cargo features the extension was built with
  # (gems/rfd/docs/contributors/design.md, "Backends and Cargo features").
  FEATURES = Ferro::Rfd::FEATURES

  # Whether rfd's XDG desktop portal backend serves this build: Linux, with
  # neither GTK backend chosen at install (rfd src/backend.rs:8-22).
  PORTAL = PLATFORM == :linux && !FEATURES.intersect?(%w[gtk3 gtk4])

  # Whether rfd's GTK3 backend serves this build.
  GTK3 = PLATFORM == :linux && FEATURES.include?("gtk3")

  # Whether this build's rfd reads through a Wayland window and display:
  # the portal built with wayland (gems/rfd/docs/contributors/design.md, "Wayland").
  READS_WAYLAND = PORTAL && FEATURES.include?("wayland")

  # Whether this build's rfd runs GTK4, which raises Error without a display
  # (gems/rfd/docs/contributors/design.md, "The GTK backends").
  GTK4 = PLATFORM == :linux && FEATURES.include?("gtk4")

  # Whether a terminal method that rfd runs without a window, off the
  # main thread on macOS or without a display under GTK4, ends in a
  # refusal, REFUSAL. Elsewhere under where_no_dialog_opens the dialog is
  # never shown: it is nil or Cancel, or not yet begun, as an async dialog
  # is.
  REFUSES_WITHOUT_A_DESKTOP = PLATFORM == :macos || GTK4

  # What that refusal raises: ThreadError on macOS, for a dialog started
  # from a thread rfd cannot show it from, and Ferro::Rfd::Error under
  # GTK4, for rfd's panic without a display.
  REFUSAL = (PLATFORM == :macos) ? ThreadError : Ferro::Rfd::Error

  # Whether a sync terminal method shows a real dialog here whatever the
  # test arranges: Windows' dialogs, and GTK3's, which waits forever
  # without a display. Tests that call one run in test/desktop, where they
  # close it; the rest run in the core suite.
  SYNC_SHOWS_A_DIALOG = PLATFORM == :windows || (PLATFORM == :linux && FEATURES.include?("gtk3"))

  # Runs the block where a terminal method the gem failed to refuse still
  # opens no dialog, and returns the block's value; a failed assertion
  # inside fails the test. On macOS the block runs on a Ruby thread with no
  # running app, where rfd's own refusal fires first. Under GTK it runs
  # without a display (rfd's GTK backends start an async dialog as its
  # future is made, src/backend/gtk3/gtk_future.rs:54-65,
  # src/backend/gtk4.rs:61-72), where GTK3's thread ends and GTK4 raises
  # Error. Under the portal it runs with D-Bus pointed at nothing and no
  # zenity on PATH, so rfd answers nil or Cancel at once
  # (src/backend/xdg_desktop_portal.rs:104-111, :314-317). On Windows an
  # async dialog starts nothing until its Future is polled.
  private def where_no_dialog_opens(&block)
    case PLATFORM
    when :macos then Thread.new(&block).value
    when :linux then (PORTAL ? without_portal_or_zenity(&block) : without_a_display(&block))
    else block.call
    end
  end

  # Calls a terminal method once where_no_dialog_opens, and returns its
  # answer, or nil where the refusal is the answer.
  private def first_terminal_call(&call)
    REFUSES_WITHOUT_A_DESKTOP ? assert_raises(REFUSAL, &call) : call.call
  end

  private def without_a_display(&)
    with_environment({ "DISPLAY" => nil, "WAYLAND_DISPLAY" => nil }, &)
  end

  private def without_portal_or_zenity(&)
    Dir.mktmpdir("ferro-rfd-empty") do |empty|
      with_environment({ "PATH" => empty, "DBUS_SESSION_BUS_ADDRESS" => "unix:path=#{empty}/no-bus" }, &)
    end
  end

  # Runs the block with +changes+ made to ENV (nil removes a variable),
  # and puts ENV back.
  private def with_environment(changes)
    saved = changes.to_h { |name, _| [name, ENV[name]] }
    changes.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| ENV[name] = value }
  end

  # A parent window for set_parent: anything that answers window_handle
  # and display_handle.
  Parent = Data.define(:window_handle, :display_handle)

  # Text no Rust String can hold: Latin-1's "Café" as binary bytes, which
  # do not convert to UTF-8, and the same bytes marked as UTF-8, which they
  # are not.
  NOT_UTF8 = "Caf\xE9".b.freeze
  BROKEN_UTF8 = "Caf\xE9".dup.force_encoding(Encoding::UTF_8).freeze

  # A child runs outside Bundler: it needs only the gems' lib directories and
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

  # The longest String this Ruby holds, or the first one past 32 bits where
  # its lengths are wider. Ruby 4.0 on Windows, where a C long is 32 bits,
  # builds none past 2**31 - 1 bytes, and its String#b, String#byteslice,
  # and String#freeze go wrong on one of exactly that length, so a test of
  # that length is the test of the fault. A Ruby with 64-bit lengths has no
  # such limit, so the same test passes it 2**31, which it treats as any
  # other. Asking for a buffer of 2**62 bytes, more than any machine has, raises
  # RangeError at once on a Ruby whose lengths are 32 bits, and NoMemoryError on
  # one whose lengths are wider, before either allocates anything. (A buffer
  # of 2**31 bytes would cost 2 GiB that the process keeps.)
  private def longest_string_size
    String.new(capacity: 2 ** 62)
    2 ** 31
  rescue RangeError
    (2 ** 31) - 1
  rescue NoMemoryError
    2 ** 31
  end

  # Ruby source for a String of +size+ bytes, binary or UTF-8, whose first
  # and last bytes are +byte+ and whose others are zero. String#* of one
  # zero byte takes a zeroed buffer from calloc and writes none of it (Ruby
  # v4.0.10 string.c:2608-2620), so on Linux a child holds almost none of a
  # String of 2 GiB made this way, where one of "a" holds all of it and
  # takes a second to fill, and only a copy the code under test writes
  # costs its length. Windows still counts the whole buffer against its
  # commit limit.
  private def long_string_source(size, byte, binary:)
    zero = binary ? '"\0".b' : '"\0"'
    "(#{zero} * #{size}).tap { |s| s.setbyte(0, #{byte}); s.setbyte(#{size - 1}, #{byte}) }"
  end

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
    Open3.popen3(UNBUNDLED.merge(env), RbConfig.ruby, *[*LIBS, *BUNDLED_PATHS].flat_map { |path| ["-I", path] }, "-") do |stdin, stdout, stderr, thread|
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
end
