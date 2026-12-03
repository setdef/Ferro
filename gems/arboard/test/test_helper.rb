# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard"
require "fileutils"
require "json"
require "minitest/autorun"
require "rbconfig"
require "tmpdir"
require "tasks/desktop"
require "tasks/class_lookups"

# Fails each test in which magnus looks up a wrapped type's class, which
# Init_ resolves so that Ractors never race for it.
ClassLookups.watch

# A clipboard is the session's, so only the desktop tests, in
# test/desktop/, open one (doc/contributors/design/gate.md, "The tripwire").
Desktop.guard(Ferro::Arboard::Clipboard.singleton_class, :new, "Clipboard.new opens this session's clipboard")

# The desktop tests drive the real system clipboard, so they overwrite
# whatever you had copied. In a desktop run with a session, the helper
# saves its text before the suite and puts it back after; anything other
# than text (an image, a file list) is lost.
module ClipboardSuite
  # The platform the extension was built for, as arboard's cfg decides it.
  PLATFORM = Ferro::Arboard.const_get(:PLATFORM)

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
  # test ran next (doc/contributors/design/gems/arboard.md, "A write right
  # after a clear, on X11").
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

  # For a test of an item that exists on one platform only, such as
  # SetExtWindows or the Linux selections, which the gem defines only there.
  # A test of code shared by every platform passes the platform, or a table of
  # what each does, as a value and runs everywhere, so it never skips.
  private def skip_unless_platform(platform)
    skip "#{platform} only; this extension was built for #{PLATFORM}" unless PLATFORM == platform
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
