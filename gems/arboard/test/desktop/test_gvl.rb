# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "open3"
require "rbconfig"

# Every call into arboard can block, so each releases Ruby's global VM lock
# (ext/ferro_arboard_dylib/src/gvl.rs).
# On every system a read can block on the program that owns the clipboard,
# and a write or a clear on the system's clipboard service; on Linux a write
# that waits serves the clipboard until another program takes it.
#
# These tests count the releases (ext/ferro_arboard_core/src/gvl.rs) rather than time a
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

  # Every platform's reads can block, and so release the lock
  # (ext/ferro_arboard_dylib/src/gvl.rs).
  def test_reads_release_the_lock
    clipboard.set_text("read me")

    assert_equal 1, releases { clipboard.get_text }
  end

  # A read waits for the program that owns the clipboard to supply what it
  # promised. On macOS an owner may promise its data and supply it only
  # when a program reads it (an NSPasteboardItem data provider); on Windows
  # it may set a format with delayed rendering and render it only when
  # asked (WM_RENDERFORMAT). Either way the read lasts as long as the owner
  # takes, so it releases the lock. Each owner below, in a child process, supplies "lazy" two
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

  # The suite has an owner for macOS and for Windows only, a program that
  # uses the system's own API to supply late, so the test is defined where
  # one exists.
  if LAZY_OWNERS.key?(PLATFORM)
    def test_a_read_that_waits_for_the_owner_lets_other_threads_run
      script = LAZY_OWNERS.fetch(PLATFORM)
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
  end

  # A write or a clear waits too: on X11 for the X server's connection, on
  # Windows while arboard retries opening the clipboard (src/platform/
  # windows.rs:536-561), on macOS for the pasteboard server. So each
  # releases the lock, as every call into arboard but opening on macOS and
  # Windows does (ext/ferro_arboard_dylib/src/gvl.rs).
  def test_writes_and_clears_release_the_lock
    assert_equal 1, releases { clipboard.set_text("short") }
    assert_equal 1, releases { clipboard.set.html("<b>short</b>", nil) }
    assert_equal 1, releases { clipboard.clear }
    assert_equal 1, releases { clipboard.clear_with.default }
  end
end
