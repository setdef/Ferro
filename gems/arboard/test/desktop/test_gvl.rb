# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"
require "rbconfig"

# Every call into arboard can block, so each releases Ruby's global VM lock
# (docs/contributors/design/gems/arboard.md, "Which calls release the GVL").
# On every system a read can block on the program that owns the clipboard,
# and a write or a clear on the system's clipboard service; on Linux a write
# that waits serves the clipboard until another program takes it.
#
# These tests count the releases (gvl.rs RELEASES) rather than time a
# spinning thread. A released lock does not promise another thread runs:
# from Ruby 4.0.6 on, a thread back from a short blocking region takes the
# lock straight back when the thread it woke has not started yet
# (thread_pthread.c:846-867 and :1055-1066 at v4.0.9), and a spinner test
# failed that way in a few runs in ten. test_linux.rb shows a released lock
# at work: another thread replaces the text while a write waits. A read
# that waits seconds for its owner is long enough for another thread to
# run, so test_a_read_that_waits_for_the_owner_lets_other_threads_run looks
# for that thread's note from the middle of the read.
#
# The count comes from the private Clipboard#native_gvl_releases, a hook
# that exists only in the repository's build (the test-hooks feature,
# .agents/skills/bind-crate/SKILL.md, Test hooks). The packaged gem has
# no such method.
class TestGvl < Minitest::Test
  include ClipboardSuite

  # How many more calls released the lock while the block ran. The block's
  # result does not matter here, only its path: on X11 a read can find
  # nothing when another test's clear lands late (Clipboard#clear), and it
  # takes the same path either way.
  private def releases
    before = clipboard.__send__(:native_gvl_releases)
    begin
      yield
    rescue Ferro::Arboard::Error::ContentNotAvailable
      nil
    end
    clipboard.__send__(:native_gvl_releases) - before
  end

  # Every platform's reads can block, and so release the lock
  # (BLOCKS_ON_READS in ext/ferro_arboard/src/lib.rs).
  def test_reads_release_the_lock
    clipboard.set_text("read me")

    assert_equal 1, releases { clipboard.get_text }
  end

  # A read waits for the program that owns the clipboard to supply what it
  # promised. On macOS an owner may promise its data and supply it only
  # when a program reads it (an NSPasteboardItem data provider); on Windows
  # it may set a format with delayed rendering and render it only when
  # asked (WM_RENDERFORMAT). Either way the read lasts as long as the owner
  # takes, so it releases the lock
  # (docs/contributors/design/gems/arboard.md, "Which calls release the
  # GVL"). Each owner below, in a child process, supplies "lazy" two
  # seconds after it is asked, and a thread here notes the time every
  # hundredth of a second, which it can do in the middle of the read only if
  # the lock was released.
  LAZY_OWNERS = {
    # JavaScript for Automation, which every Mac's osascript runs, with
    # its bridge to AppKit.
    macos: <<~JAVASCRIPT,
      ObjC.import("AppKit");
      ObjC.registerSubclass({
        name: "FerroArboardLazyOwner",
        protocols: ["NSPasteboardItemDataProvider"],
        methods: {
          "pasteboard:item:provideDataForType:": {
            types: ["void", ["id", "id", "id"]],
            implementation: function (pasteboard, item, type) {
              delay(2);
              item.setStringForType($("lazy"), type);
            },
          },
          "pasteboardFinishedWithDataProvider:": {
            types: ["void", ["id"]],
            implementation: function (pasteboard) {},
          },
        },
      });
      var owner = $.FerroArboardLazyOwner.alloc.init;
      var item = $.NSPasteboardItem.alloc.init;
      item.setDataProviderForTypes(owner, $(["public.utf8-plain-text"]));
      $.NSPasteboard.generalPasteboard.clearContents;
      $.NSPasteboard.generalPasteboard.writeObjects($([item]));
      $.NSFileHandle.fileHandleWithStandardOutput.writeData($("ready\\n").dataUsingEncoding($.NSUTF8StringEncoding));
      $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(60));
    JAVASCRIPT
    # Ruby, with Fiddle: a hidden window that owns CF_UNICODETEXT, set with
    # no data, and renders it when WM_RENDERFORMAT asks.
    windows: <<~RUBY,
      require "fiddle"
      require "fiddle/import"

      module User32
        extend Fiddle::Importer
        dlload "user32.dll"
        extern "unsigned short RegisterClassW(void*)"
        extern "void* CreateWindowExW(unsigned int, void*, void*, unsigned int, int, int, int, int, void*, void*, void*, void*)"
        extern "long long DefWindowProcW(void*, unsigned int, unsigned long long, long long)"
        extern "int GetMessageW(void*, void*, unsigned int, unsigned int)"
        extern "int TranslateMessage(void*)"
        extern "long long DispatchMessageW(void*)"
        extern "int OpenClipboard(void*)"
        extern "int EmptyClipboard()"
        extern "void* SetClipboardData(unsigned int, void*)"
        extern "int CloseClipboard()"
      end

      module Kernel32
        extend Fiddle::Importer
        dlload "kernel32.dll"
        extern "void* GlobalAlloc(unsigned int, unsigned long long)"
        extern "void* GlobalLock(void*)"
        extern "int GlobalUnlock(void*)"
        extern "void* GetModuleHandleW(void*)"
      end

      CF_UNICODETEXT = 13
      WM_RENDERFORMAT = 0x0305
      WM_RENDERALLFORMATS = 0x0306

      procedure = Fiddle::Closure::BlockCaller.new(Fiddle::TYPE_LONG_LONG,
        [Fiddle::TYPE_VOIDP, Fiddle::TYPE_UINT, Fiddle::TYPE_ULONG_LONG, Fiddle::TYPE_LONG_LONG]) do |window, message, wparam, lparam|
        if message == WM_RENDERFORMAT && wparam == CF_UNICODETEXT
          sleep 2
          text = "lazy\\0".encode(Encoding::UTF_16LE).b
          memory = Kernel32.GlobalAlloc(2, text.bytesize) # GMEM_MOVEABLE
          Fiddle::Pointer.new(Kernel32.GlobalLock(memory).to_i)[0, text.bytesize] = text
          Kernel32.GlobalUnlock(memory)
          User32.SetClipboardData(CF_UNICODETEXT, memory)
          0
        elsif message == WM_RENDERALLFORMATS
          0
        else
          User32.DefWindowProcW(window, message, wparam, lparam)
        end
      end

      name = "FerroArboardLazyOwner\\0".encode(Encoding::UTF_16LE).b
      class_name = Fiddle::Pointer.malloc(name.bytesize, Fiddle::RUBY_FREE)
      class_name[0, name.bytesize] = name
      instance = Kernel32.GetModuleHandleW(nil)
      # A WNDCLASSW (winuser.h), 72 bytes on x64: style, the procedure,
      # two counts of extra bytes, the instance, three handles, the menu's
      # name, and the class's name.
      window_class = [0, procedure.to_i, 0, 0, instance.to_i, 0, 0, 0, 0, class_name.to_i].pack("L x4 Q l l Q Q Q Q Q Q")
      User32.RegisterClassW(Fiddle::Pointer[window_class]).nonzero? or abort "RegisterClassW failed"
      window = User32.CreateWindowExW(0, class_name, class_name, 0, 0, 0, 0, 0, nil, nil, instance, nil)
      abort "CreateWindowExW failed" if window.to_i.zero?
      User32.OpenClipboard(window).nonzero? or abort "OpenClipboard failed"
      User32.EmptyClipboard
      User32.SetClipboardData(CF_UNICODETEXT, nil)
      User32.CloseClipboard
      $stdout.puts "ready"
      $stdout.flush
      message = Fiddle::Pointer.malloc(48, Fiddle::RUBY_FREE)
      while User32.GetMessageW(message, nil, 0, 0).positive?
        User32.TranslateMessage(message)
        User32.DispatchMessageW(message)
      end
    RUBY
  }.freeze

  def test_a_read_that_waits_for_the_owner_lets_other_threads_run
    script = LAZY_OWNERS.fetch(PLATFORM) { skip "an owner that supplies its data late needs macOS or Windows" }
    clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    noted = [clock.call]
    noter = Thread.new { loop { noted << clock.call if clock.call - noted.last >= 0.01 } }
    Dir.mktmpdir("ferro-lazy-owner") do |dir|
      # A file, not -e, which Ruby on Windows expands as a shell would.
      path = File.join(dir, (PLATFORM == :macos) ? "owner.js" : "owner.rb")
      File.write(path, script)
      command = (PLATFORM == :macos) ? ["osascript", "-l", "JavaScript", path] : [RbConfig.ruby, path]
      IO.popen(command) do |owner|
        assert_equal "ready\n", owner.gets, "the owner never set the clipboard"
        started = clock.call

        text = clipboard.get_text

        finished = clock.call
        Process.kill(:KILL, owner.pid)

        assert_equal "lazy", text
        assert_operator finished - started, :>=, 1.5, "the read did not wait for the owner"
        assert noted.any? { |time| time > started + 0.3 && time < finished - 0.2 },
          "no other thread ran while the read waited"
      end
    end
  ensure
    noter&.kill
  end

  # Only Linux has a write that waits (SetExtLinux#wait_until).
  def test_a_write_that_waits_releases_the_lock
    skip_unless_platform(:linux)
    past = Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1

    assert_equal 1, releases { clipboard.set.wait_until(past).text("waited") }
  end

  # A write or a clear waits too: on X11 for the X server's connection, on
  # Windows while arboard retries opening the clipboard (src/platform/
  # windows.rs:536-561), on macOS for the pasteboard server. So each
  # releases the lock, as every call into arboard but opening on macOS and
  # Windows does (docs/contributors/design/gems/arboard.md, "Which calls
  # release the GVL").
  def test_writes_and_clears_release_the_lock
    assert_equal 1, releases { clipboard.set_text("short") }
    assert_equal 1, releases { clipboard.set.html("<b>short</b>", nil) }
    assert_equal 1, releases { clipboard.clear }
    assert_equal 1, releases { clipboard.clear_with.default }
  end

  # The scripts below hold the clipboard in a write that waits for another
  # program (SetExtLinux#wait), on a thread of their own, so a second call
  # on the same Clipboard waits for its lock. Only Linux has such a write.
  # Each starts a watchdog process that prints a mark and then sets the
  # text after 120 seconds, ending the wait if nothing else did; a test
  # that sees the mark fails. The delay only bounds a failing run. The holder owns the text once a second Clipboard
  # reads it back (arboard serves the read in process, x11.rs:307-308).
  HOLD = <<~RUBY
    require "ferro/arboard"
    require "rbconfig"

    mark, marker = IO.pipe
    watchdog = spawn(RbConfig.ruby, "-I", $LOAD_PATH.first, "-e",
      %(sleep 120; puts "fired"; $stdout.flush; require "ferro/arboard"; Ferro::Arboard::Clipboard.new.set_text("watchdog")),
      out: marker)
    marker.close
    clipboard = Ferro::Arboard::Clipboard.new
    probe = Ferro::Arboard::Clipboard.new
    holder = Thread.new { clipboard.set.wait.text("held") }
    Thread.pass until (probe.get_text rescue nil) == "held"
  RUBY

  # Ends the holder's wait by setting the text from another Clipboard, as
  # arboard's own wait test does, and reports whether the watchdog fired.
  RELEASE = <<~RUBY
    Ferro::Arboard::Clipboard.new.set_text("released") if holder.alive?
    holder.join
    Process.kill(:KILL, watchdog)
    Process.wait(watchdog)
    fired = mark.read
  RUBY

  # The value of +script+, run in a child Ruby, which prints it as JSON.
  private def in_child(script)
    output, errors, status = Open3.capture3(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__),
      stdin_data: "require \"json\"\n#{script}\n$stdout.binmode.write(JSON.generate(result))\n", binmode: true)
    assert_predicate status, :success?, "the child Ruby failed: #{errors}"
    JSON.parse(output)
  end

  # Ruby asks an exception for its backtrace while raising it, with the
  # thread marked as raising (setup_exception, eval.c:542-543, and
  # rb_get_backtrace, error.c:1929, at v4.0.9). A thread so marked runs no
  # interrupts (thread.c:2625), so one made pending there stays pending.
  # rb_thread_call_without_gvl2 skips its work while any interrupt is
  # pending (thread.c:320-327), so a gem built on it would give up, run
  # the read with the GVL held, and refuse the busy lock with ClipboardOccupied.
  # Raised inside a backtrace, that exception turns into a fatal jump
  # (eval.c:542, :561, :612-615) that the outer raise drops, so the read
  # returned nothing. Now the read waits for the lock with the GVL
  # released: the releaser thread runs only once the reader sleeps in that
  # wait, and the read returns only after the releaser frees the lock, so
  # the read's text proves the order. The child process keeps Ruby's
  # raising state, and any fatal end, out of this run.
  def test_a_call_made_while_raising_with_an_interrupt_pending_waits_for_the_lock_with_the_gvl_released
    skip_unless_platform(:linux)
    read, fired = in_child(<<~RUBY)
      #{HOLD}
      class ReadWhileRaising < StandardError
        attr_reader :read

        def initialize(&reader)
          super("read while raising")
          @reader = reader
        end

        def backtrace
          reader, @reader = @reader, nil
          @read = reader.call if reader
          super
        end
      end

      reader = Thread.current
      releaser = Thread.new do
        Thread.pass until reader.status == "sleep"
        Ferro::Arboard::Clipboard.new.set_text("released")
      end
      read = begin
        raise ReadWhileRaising.new { Thread.current.wakeup; clipboard.get_text }
      rescue ReadWhileRaising => e
        e.read
      end
      releaser.join
      #{RELEASE}
      result = [read, fired]
    RUBY

    assert_equal "released", read
    assert_empty fired, "only the watchdog freed the lock"
  end

  # A call waiting for the lock another thread holds through a wait has an
  # unblocking function, which ends the wait for Thread#raise and
  # Thread#kill (thread.c:2969-2982, :3007-3027 at v4.0.9). The holder is
  # still waiting when the waiter ends, so the waiter did not wait for it.
  def test_thread_raise_ends_a_wait_for_the_lock
    skip_unless_platform(:linux)
    error, holding, fired = in_child(<<~RUBY)
      #{HOLD}
      waiter = Thread.new { clipboard.get_text }
      waiter.report_on_exception = false
      Thread.pass until waiter.status == "sleep"
      waiter.raise(IOError, "raised")
      error = begin
        waiter.join
        nil
      rescue IOError => e
        e.message
      end
      holding = holder.alive?
      #{RELEASE}
      result = [error, holding, fired]
    RUBY

    assert_equal "raised", error
    assert holding, "the waiter ended only once the holder did"
    assert_empty fired, "only the watchdog freed the lock"
  end

  # An interrupt that raises nothing (Thread#wakeup, a signal trap that
  # returns) runs the unblocking function and ends the waiter's wait without
  # a turn; Ruby handles the interrupt and the call waits again (gvl.rs
  # drive). Each wait counts a release, so a count that grew while the
  # thread sleeps again shows the retry, and the read returning the
  # releaser's text shows it still waited for the lock.
  def test_a_wakeup_that_raises_nothing_leaves_the_waiter_waiting_for_the_lock
    skip_unless_platform(:linux)
    read, fired = in_child(<<~RUBY)
      #{HOLD}
      waiter = Thread.new { clipboard.get_text }
      Thread.pass until waiter.status == "sleep"
      before = clipboard.__send__(:native_gvl_releases)
      waiter.wakeup
      Thread.pass until clipboard.__send__(:native_gvl_releases) > before && waiter.status == "sleep"
      #{RELEASE}
      read = waiter.value
      result = [read, fired]
    RUBY

    assert_equal "released", read
    assert_empty fired, "only the watchdog freed the lock"
  end

  def test_thread_kill_ends_a_wait_for_the_lock
    skip_unless_platform(:linux)
    status, holding, fired = in_child(<<~RUBY)
      #{HOLD}
      waiter = Thread.new { clipboard.get_text }
      Thread.pass until waiter.status == "sleep"
      waiter.kill
      waiter.join
      status = waiter.status
      holding = holder.alive?
      #{RELEASE}
      result = [status, holding, fired]
    RUBY

    assert_equal false, status
    assert holding, "the waiter ended only once the holder did"
    assert_empty fired, "only the watchdog freed the lock"
  end
end
