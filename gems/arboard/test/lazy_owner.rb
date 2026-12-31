# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "rbconfig"

# A program that owns the clipboard and supplies its text only some time
# after it is asked, so a read lasts that long. On macOS an owner may
# promise its data and supply it only when a program reads it (an
# NSPasteboardItem data provider); on Windows it may set a format with
# delayed rendering and render it only when asked (WM_RENDERFORMAT). The
# suite has an owner for these two systems only, each a program that uses
# the system's own API. An owner prints "ready" once it owns the clipboard,
# "asked" once a program reads it, and supplies "lazy" +DELAY+ seconds
# later.
module LazyOwner
  SCRIPTS = {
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
              $.NSFileHandle.fileHandleWithStandardOutput.writeData($("asked\\n").dataUsingEncoding($.NSUTF8StringEncoding));
              delay(DELAY);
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
          $stdout.puts "asked"
          $stdout.flush
          sleep DELAY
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
      # A test that fails may leave the owner behind, so it ends by itself.
      Thread.new { sleep 120; Process.exit!(1) }
      message = Fiddle::Pointer.malloc(48, Fiddle::RUBY_FREE)
      while User32.GetMessageW(message, nil, 0, 0).positive?
        User32.TranslateMessage(message)
        User32.DispatchMessageW(message)
      end
    RUBY
  }.freeze

  # The command that runs +platform+'s owner, from a file it writes in
  # +dir+: not from <tt>-e</tt>, which Ruby on Windows expands as a shell
  # would. The owner supplies its text +delay+ seconds after it is asked.
  def self.command(platform, dir, delay:)
    macos = platform == :macos
    path = File.join(dir, macos ? "owner.js" : "owner.rb")
    File.write(path, SCRIPTS.fetch(platform).sub("DELAY", delay.to_s))
    macos ? ["osascript", "-l", "JavaScript", path] : [RbConfig.ruby, path]
  end
end
