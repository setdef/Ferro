# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard"
require "fileutils"
require "json"
require "minitest/autorun"
require "rbconfig"
require "tmpdir"
require "yaml"
require "tasks/desktop"
require "tasks/class_lookups"
require "tasks/data_members"
require "tasks/memory_limit"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# Fails the suite if a Data subclass of the gem had no members resolved
# when the gem loaded, so that Ractors never make the first write of them
# (docs/contributors/design/translation.md, "Ractors").
DataMembers.watch("Ferro::Arboard")

# A clipboard is the session's, so only the desktop tests, in
# test/desktop/, open one (docs/contributors/design/gate.md, "The tripwire").
Desktop.guard(Ferro::Arboard::Clipboard.singleton_class, :new, "Clipboard.new opens this session's clipboard")

# The desktop tests drive the real system clipboard, so they overwrite
# whatever you had copied. In a desktop run with a session, the helper
# saves its text before the suite and puts it back after; anything other
# than text (an image, a file list) is lost.
module ClipboardSuite
  # The platform the extension was built for, as arboard's cfg decides it.
  PLATFORM = Ferro::Arboard.const_get(:PLATFORM)

  # The gem's directory.
  ROOT = File.expand_path("..", __dir__)

  # The features of the gems the gem requires at exact versions, as
  # <tt>ferro/std</tt> names ferro-std, in the order needs.yml lists them,
  # which is the order the gem loads them.
  NEEDED_FEATURES = YAML.safe_load_file(File.join(ROOT, "ext", "ferro_arboard", "needs.yml")).keys
    .map { |name| name.sub("-", "/") }.freeze

  # The directory of the gem whose feature is +feature+, as
  # <tt>ferro/std</tt>.
  def self.dir_of(feature)
    File.expand_path("../..", $LOAD_PATH.resolve_feature_path(feature).last).delete_suffix("/lib")
  end

  # The gem's lib directory, and those of the gems it requires at exact
  # versions, which it loads first, for child processes.
  LIBS = [File.join(ROOT, "lib"), *NEEDED_FEATURES.map { |feature| File.join(dir_of(feature), "lib") }].freeze

  # The -I arguments that put LIBS on a child's load path.
  INCLUDES = LIBS.flat_map { |lib| ["-I", lib] }.freeze

  # The folder the extension and arboard's shared library loaded from.
  NATIVE = Ferro::Std.const_get(:DllFolders)
    .native_folder(File.join(ROOT, "lib", "ferro", "arboard"), "ferro_arboard", $LOAD_PATH.resolve_feature_path("ferro/arboard/ferro_arboard"))

  # The file name of arboard's shared library, as Cargo names a dylib.
  DYLIB = /\A(?:lib)?ferro_arboard_dylib\.(?:so|dylib|dll)\z/

  # The file name of arboard's shared library, as the build copied it beside
  # the extension.
  def self.dylib
    Dir.children(NATIVE).find { |name| name.match?(DYLIB) } or
      raise "no shared library of arboard in #{NATIVE}; compile the gem first"
  end

  # PATH without the extension's folder. On a Windows Ruby without
  # RubyInstaller, loading the gem here put that folder first on PATH, where
  # a child would find arboard's shared library whatever the child loads.
  def self.path_without_native
    native = NATIVE.tr("\\", "/")
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).reject { |entry| entry.tr("\\", "/").casecmp?(native) }
      .join(File::PATH_SEPARATOR)
  end

  # The environment of a child that bundles nothing, as an installed app's
  # Ruby does.
  UNBUNDLED = %w[BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_SETUP BUNDLER_VERSION RUBYOPT RUBYLIB]
    .to_h { |name| [name, nil] }.freeze

  # Whether arboard takes the Wayland data-control protocol in this process:
  # a build with wayland-data-control, on a Wayland session, tries it before
  # X11 (src/platform/linux/mod.rs:132-149). Without the feature arboard
  # always speaks X11, whatever the session, and the tests branch on this so
  # each build is held to its own behavior.
  def self.wayland?
    PLATFORM == :linux && Ferro::Arboard::FEATURES.include?("wayland-data-control") && ENV.key?("WAYLAND_DISPLAY")
  end

  if Desktop.allowed? && !Desktop.session_unavailable_reason
    saved = begin
      Ferro::Arboard::Clipboard.new.get_text
    rescue Ferro::Arboard::Error
      nil
    end

    Minitest.after_run do
      clipboard = Ferro::Arboard::Clipboard.new
      saved ? clipboard.set_text(saved) : clipboard.clear
    end
  end

  # On X11, arboard's server thread handles a SelectionClear event when it
  # reaches it, by dropping this process's data for that selection, and never
  # checks whether a later write replaced the data (arboard 3.7.0
  # src/platform/linux/x11.rs:835-856). A clear sends this process one
  # (x11.rs:233-242), and so does a child process that takes a selection this
  # process owns. A test that writes the selection before the thread reaches
  # the event then reads nothing back, so one test's clear could fail whichever
  # test ran next (setdef/Ferro#16).
  #
  # So after each desktop test on X11, the suite waits until the thread
  # has handled every event sent so far. X11 delivers one connection's
  # events in order. The suite writes the Clipboard selection, so this
  # process owns it, and reads it back, which asks the X server who owns
  # it (x11.rs:452-463): by that reply the server has handled the clear
  # and the write. Then a helper process reads the selection. The server
  # passes that read to this process as a SelectionRequest, after every
  # earlier event, and the helper has its answer only once the thread has
  # handled the request (x11.rs:600-719), and so every event before it.
  module X11Events
    # The helper: a process that reads the Clipboard selection for each
    # line it is given, then answers with a line. It never writes, so
    # every read goes to the selection's owner over X.
    HELPER = <<~RUBY
      require "ferro/arboard"
      clipboard = Ferro::Arboard::Clipboard.new
      $stdout.sync = true
      $stdin.each_line do
        begin
          clipboard.get_text
        rescue Ferro::Arboard::Error
          nil
        end
        puts
      end
    RUBY

    # Whether arboard speaks X11 in this process: on Linux, unless a build
    # with wayland-data-control has a Wayland display to take first
    # (src/platform/linux/mod.rs:132-149).
    def self.x11?
      PLATFORM == :linux && !ClipboardSuite.wayland?
    end

    # Waits until arboard's server thread has handled every event sent to
    # this process, through +clipboard+. The read back finds nothing when
    # a late event drops the write, after the reply that matters.
    def self.settle(clipboard)
      clipboard.set_text("settled")
      begin
        clipboard.get_text
      rescue Ferro::Arboard::Error::ContentNotAvailable
        nil
      end
      helper.puts
      helper.gets or raise "the X11 helper process ended"
    end

    # Starts the helper from a file, since its standard input carries the
    # lines it answers, so the program cannot come in on it, and an
    # <tt>-e</tt> argument is expanded by Ruby on Windows as a shell would
    # (<tt>cmdglob</tt>, Ruby v4.0.10 <tt>win32/win32.c:1685-1859</tt>).
    def self.helper
      @helper ||= begin
        lib = File.expand_path("../lib", __dir__)
        dir = Dir.mktmpdir("ferro-x11-helper")
        script = File.join(dir, "helper.rb")
        File.write(script, HELPER)
        io = IO.popen([RbConfig.ruby, "-I", lib, script], "r+")
        Minitest.after_run do
          io.close
          FileUtils.remove_entry(dir)
        end
        io
      end
    end
    private_class_method :helper
  end

  # Under Wayland, a write returns before the compositor has the selection.
  # wl-clipboard-rs reports a write done once a thread of its own has
  # queued the request that sets the selection (wl-clipboard-rs 0.9.4
  # src/copy.rs:953-957, :1050-1061), but the request waits in the
  # connection's buffer (wayland-backend 0.3.17
  # src/rs/client_impl/mod.rs:482) until that thread first dispatches
  # (src/copy.rs:567-570; wayland-client 0.31.15 src/event_queue.rs:404),
  # which can be after the write returns. A read on a new connection that
  # the compositor handles first sees the selection from before the write,
  # which is empty or has other types, so it raises ContentNotAvailable
  # (src/paste.rs:249, :392) or reads what the last test left. A loaded
  # machine does this: with six busy processes sharing two cores, a few
  # iterations in a hundred of this gem's clipboard tests failed so.
  #
  # So under Wayland each write waits until the threads it started have
  # dispatched, which they do after they send the request: such a thread
  # sleeps in poll, where one that has not yet dispatched is runnable. A
  # thread that is gone has served its source and finished. The wait is
  # best effort, since a thread of this process that a test starts at the
  # same time may keep running, and it ends after two seconds.
  module WaylandWrites
    TASKS = "/proc/self/task"

    # Each is a method of its own, not one define_method over a block: Ruby
    # refuses a call from another Ractor to a method a block defined, since
    # the block belongs to the Ractor that made it, and the Ractor tests
    # write from another Ractor.
    def native_set_text(*)
      WaylandWrites.dispatching { super(*) }
    end

    def native_set_html(*)
      WaylandWrites.dispatching { super(*) }
    end

    def native_set_image(*)
      WaylandWrites.dispatching { super(*) }
    end

    def native_set_file_list(*)
      WaylandWrites.dispatching { super(*) }
    end

    private :native_set_text, :native_set_html, :native_set_image, :native_set_file_list

    # The block's value, once the threads it started have dispatched.
    def self.dispatching
      before = Dir.children(TASKS)
      result = yield
      await_dispatch(before)
      result
    end

    # Waits until every thread that began since +before+ is not runnable.
    def self.await_dispatch(before)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
      until (Dir.children(TASKS) - before).none? { |thread| runnable?(thread) }
        return if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        sleep 0.001
      end
    end

    # Whether the kernel has +thread+ running or ready to run
    # (proc_pid_stat(5): the field after the name in parentheses).
    def self.runnable?(thread)
      stat = File.read("#{TASKS}/#{thread}/stat")
      stat[stat.rindex(")") + 2] == "R"
    rescue SystemCallError
      false
    end
  end

  Ferro::Arboard::Clipboard.prepend(WaylandWrites) if Desktop.allowed? && wayland?

  # What a child Ruby runs for +script+, which uses the gem: the script as it
  # is. Every test that starts such a child asks this for its script, so that
  # the suite can have each child use the gem another way.
  private def child_script(script)
    script
  end

  # Settles X11's events once a desktop test ends (X11Events).
  def teardown
    X11Events.settle(clipboard) if Desktop.allowed? && X11Events.x11?
    super
  end

  # The messages arboard 3.7.0 displays (src/common.rs:58-62).
  NOT_AVAILABLE = "The clipboard contents were not available in the requested format or the clipboard is empty."
  NOT_SUPPORTED = "The selected clipboard is not supported with the current system configuration."
  OCCUPIED = "The native clipboard is not accessible due to being held by another party."
  CONVERSION_FAILURE = "The image or the text that was about the be transferred to/from the clipboard could not " \
    "be converted to the appropriate format."

  private def clipboard
    @clipboard ||= Ferro::Arboard::Clipboard.new
  end

  # How many more calls released the lock while the block ran (the core's
  # gvl.rs), read by the private Clipboard#native_gvl_releases, a hook
  # that exists only in the repository's build (the test-hooks feature,
  # .agents/skills/bind-crate/SKILL.md, Test hooks). The block's result does
  # not matter here, only its path: on X11 a read can find nothing when
  # another test's clear lands late (Clipboard#clear), and it takes the same
  # path either way.
  private def releases
    before = clipboard.__send__(:native_gvl_releases)
    begin
      yield
    rescue Ferro::Arboard::Error::ContentNotAvailable
      nil
    end
    clipboard.__send__(:native_gvl_releases) - before
  end

  # +path+ as arboard returns it from a file list. On Windows that is the
  # path Windows resolves, with backslashes (src/platform/windows.rs:923-952),
  # where Ruby writes forward slashes.
  private def native_path(path)
    (PLATFORM == :windows) ? path.tr("/", "\\") : path
  end

  # Reading an empty clipboard either raises ContentNotAvailable or reads
  # back empty text, depending on the platform (arboard src/lib.rs:323-327).
  private def assert_no_text
    text = clipboard.get_text
    assert_empty text
  rescue Ferro::Arboard::Error::ContentNotAvailable => e
    assert_equal NOT_AVAILABLE, e.message
  end
end
