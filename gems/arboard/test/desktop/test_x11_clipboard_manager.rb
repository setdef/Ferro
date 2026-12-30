# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "rbconfig"
require "tmpdir"

# Only arboard's X11 code hands a clipboard's contents to a clipboard
# manager, and a build with wayland-data-control on a Wayland session speaks
# Wayland instead (src/platform/linux/mod.rs:132-149), so the file runs
# where arboard speaks X11 and nowhere else.
return unless ClipboardSuite::X11Events.x11?

class TestX11ClipboardManager < Minitest::Test
  include ClipboardSuite

  # A clipboard manager, in a child process, through Xlib with Fiddle. It
  # owns the CLIPBOARD_MANAGER selection, prints "ready", and waits for a
  # program to ask it to save the Clipboard selection, as arboard asks when
  # its last clipboard in a process drops (src/platform/linux/x11.rs:770-797),
  # and prints what it was asked for. Given "stall", it then never answers,
  # so arboard waits its whole 100 ms. Given "take", it waits 50 ms, inside
  # those 100, reads the Clipboard selection as UTF8_STRING, as a manager
  # saves it, and prints the text, or "nothing" when no program owns it any
  # more.
  CLIPBOARD_MANAGER = <<~RUBY
    require "fiddle"
    require "fiddle/import"

    module Xlib
      extend Fiddle::Importer
      dlload "libX11.so.6"
      extern "void* XOpenDisplay(char*)"
      extern "unsigned long XInternAtom(void*, char*, int)"
      extern "unsigned long XDefaultRootWindow(void*)"
      extern "unsigned long XCreateSimpleWindow(void*, unsigned long, int, int, unsigned int, unsigned int, unsigned int, unsigned long, unsigned long)"
      extern "int XSetSelectionOwner(void*, unsigned long, unsigned long, unsigned long)"
      extern "unsigned long XGetSelectionOwner(void*, unsigned long)"
      extern "int XConvertSelection(void*, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long)"
      extern "int XFlush(void*)"
      extern "int XNextEvent(void*, void*)"
      extern "int XGetWindowProperty(void*, unsigned long, unsigned long, long, long, int, unsigned long, void*, void*, void*, void*, void*)"
      extern "char* XGetAtomName(void*, unsigned long)"
    end

    display = Xlib.XOpenDisplay(nil)
    abort "no X display" if display.to_i.zero?
    atom = ->(name) { Xlib.XInternAtom(display, name, 0) }
    window = Xlib.XCreateSimpleWindow(display, Xlib.XDefaultRootWindow(display), 0, 0, 1, 1, 0, 0, 0)
    Xlib.XSetSelectionOwner(display, atom.("CLIPBOARD_MANAGER"), window, 0)
    abort "another program manages the clipboard" unless Xlib.XGetSelectionOwner(display, atom.("CLIPBOARD_MANAGER")) == window
    $stdout.sync = true
    puts "ready"
    event = Fiddle::Pointer.malloc(192, Fiddle::RUBY_FREE)
    next_event = ->(type) { Xlib.XNextEvent(display, event) until event[0, 4].unpack1("l") == type }
    # A SelectionRequest; its target is at byte 56 on a 64-bit system.
    next_event.(30)
    puts "asked for \#{Fiddle::Pointer.new(Xlib.XGetAtomName(display, event[56, 8].unpack1("Q")).to_i)}"
    sleep if ARGV.fetch(0) == "stall"
    sleep 0.05
    property = atom.("FERRO_ARBOARD_SAVED")
    Xlib.XConvertSelection(display, atom.("CLIPBOARD"), atom.("UTF8_STRING"), property, window, 0)
    Xlib.XFlush(display)
    # A SelectionNotify; its property, at byte 56, is None when nobody owns
    # the selection.
    next_event.(31)
    if event[56, 8].unpack1("Q").zero?
      puts "nothing"
    else
      slots = Array.new(5) { Fiddle::Pointer.malloc(8, Fiddle::RUBY_FREE) }
      Xlib.XGetWindowProperty(display, window, property, 0, 65_536, 1, 0, *slots)
      count = slots[2][0, 8].unpack1("Q")
      puts Fiddle::Pointer.new(slots[4][0, 8].unpack1("Q"))[0, count]
    end
  RUBY

  # Runs CLIPBOARD_MANAGER in +mode+ for the block, which it gives the
  # manager's output.
  private def with_clipboard_manager(mode)
    Dir.mktmpdir("ferro-clipboard-manager") do |dir|
      path = File.join(dir, "manager.rb")
      File.write(path, CLIPBOARD_MANAGER)
      manager = IO.popen([RbConfig.ruby, path, mode])
      assert_equal "ready\n", manager.gets, "the clipboard manager did not start"
      yield manager
    ensure
      if manager
        Process.kill(:KILL, manager.pid)
        manager.close
      end
    end
  end

  # The lines +manager+ prints within ten seconds.
  private def lines_of(manager)
    reader = Thread.new { manager.read }
    reader.join(10) ? reader.value.lines(chomp: true) : []
  end

  # How long arboard waits for a clipboard manager that never answers, in
  # seconds (src/platform/linux/x11.rs:787-797).
  MANAGER_WAIT = 0.1

  # On X11, dropping a process's last clipboard offers its contents to a
  # clipboard manager and waits up to 100 ms for it (src/platform/linux/
  # x11.rs:770-797). Ruby drops a clipboard as it frees it during a garbage
  # collection, holding the global VM lock, so the gem drops it on a thread
  # of its own (ext/ferro_arboard_core/src/background_drop.rs). A child process
  # here leaves its only clipboard to the collector while a manager that
  # never answers waits, and the collecting thread must not sleep through
  # that wait.
  #
  # The collection's duration can't show that: on a loaded machine one that
  # waits for nothing lasts longer than 100 ms. So the child measures the
  # time its thread spent blocked, which is what is left of the duration
  # once the time the thread ran, and the time it was ready to run and
  # waited for a processor (the second number in Linux's
  # /proc/thread-self/schedstat), are taken away. Without the thread of its
  # own that is the whole wait, and with it next to nothing. The bound is
  # half the wait, since a thread preempted as it goes to sleep sleeps for
  # less than all of it. A page read back from a saturated disk blocks a
  # thread too, so the test asks a few children in turn and fails only if
  # none stays under the bound.
  def test_dropping_the_last_clipboard_waits_for_the_manager_off_the_collector
    blocked = []
    5.times do
      blocked << seconds_blocked_collecting_the_last_clipboard
      break if blocked.last < MANAGER_WAIT / 2
    end

    assert_operator blocked.last, :<, MANAGER_WAIT / 2,
      "every collection that freed the clipboard waited for the clipboard manager: #{blocked}"
  end

  # The seconds the collecting thread is blocked in the collection that
  # frees the only clipboard of a child process, while a clipboard manager
  # that never answers is asked for it. A collection may miss the clipboard,
  # so the child collects until the manager was asked, five times at most.
  private def seconds_blocked_collecting_the_last_clipboard
    lib = File.expand_path("../../lib", __dir__)
    script = <<~RUBY
      require "ferro/arboard"
      $stdout.sync = true
      Thread.new { Ferro::Arboard::Clipboard.new.set_text("dropped by the collector") }.join
      # The clock, the time this thread has run, and the time it has waited
      # for a processor, in seconds.
      times = lambda do
        [Process.clock_gettime(Process::CLOCK_MONOTONIC), Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID),
         Integer(File.read("/proc/thread-self/schedstat").split[1]) / 1e9]
      end
      $stdin.each_line do
        before = times.()
        GC.start
        elapsed, ran, queued = times.().zip(before).map { |after, start| after - start }
        puts elapsed - ran - queued
      end
    RUBY
    with_clipboard_manager("stall") do |manager|
      IO.popen([RbConfig.ruby, "-I", lib, "-e", child_script(script)], "r+") do |child|
        blocked = Array.new(5) do
          child.puts
          seconds = Float(child.gets)
          break seconds if manager.wait_readable(1)
        end

        assert_kind_of Float, blocked, "no collection freed the clipboard"
        assert_equal "asked for SAVE_TARGETS", manager.gets(chomp: true)
        blocked
      end
    end
  end

  # A process that exits frees its last clipboard, and its contents reach a
  # clipboard manager as arboard's drop hands them over: the gem's drop on a
  # thread of its own must still run to its end before the process does
  # (ext/ferro_arboard_dylib/src/exit.rs). The manager reads
  # the contents 50 ms after it is asked, by when a process that did not
  # wait would be gone, and its selection with it.
  def test_contents_reach_a_clipboard_manager_when_the_program_exits
    lib = File.expand_path("../../lib", __dir__)
    with_clipboard_manager("take") do |manager|
      script = child_script(%(require "ferro/arboard"; Ferro::Arboard::Clipboard.new.set_text("handed over at exit")))
      assert system(RbConfig.ruby, "-I", lib, "-e", script)

      assert_equal ["asked for SAVE_TARGETS", "handed over at exit"], lines_of(manager)
    end
  end
end
