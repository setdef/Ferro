# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

#--
# SPDX-SnippetBegin
# SPDX-License-Identifier: Apache-2.0 OR MIT
# SPDX-SnippetCopyrightText: 2022 The Arboard contributors
# SPDX-SnippetComment: The selection and wait tests ported from arboard 3.7.0
#   src/lib.rs:424-480
#++

# The Linux extensions, ported from arboard's selection and wait tests
# (src/lib.rs:424-480). They run only where arboard compiles them.
class TestLinuxClipboard < Minitest::Test
  include ClipboardSuite

  def setup
    skip_unless_platform(:linux)
  end

  private def kinds
    Ferro::Arboard::LinuxClipboardKind
  end

  # The Secondary selection does not exist through Wayland's data-control
  # protocol, which only a build with wayland-data-control speaks.
  private def secondary?
    !ClipboardSuite.wayland?
  end

  def test_each_selection_holds_its_own_text
    clipboard.set.clipboard(kinds::Clipboard).text("I'm a little teapot,")
    clipboard.set.clipboard(kinds::Primary).text("short and stout,")
    clipboard.set.clipboard(kinds::Secondary).text("here is my handle") if secondary?

    assert_equal "I'm a little teapot,", clipboard.get.clipboard(kinds::Clipboard).text
    assert_equal "short and stout,", clipboard.get.clipboard(kinds::Primary).text
    assert_equal "here is my handle", clipboard.get.clipboard(kinds::Secondary).text if secondary?
  end

  # As in arboard's test, another thread replaces the text: the wait
  # releases Ruby's global lock, so the thread runs. A watchdog process
  # replaces it too, later, so a setter that fails cannot hang the suite.
  def test_wait_returns_once_another_thread_replaces_the_text
    lib = File.expand_path("../../lib", __dir__)
    watchdog_script = %(sleep 30; require "ferro/arboard"; Ferro::Arboard::Clipboard.new.set_text("watchdog"))
    watchdog = spawn(RbConfig.ruby, "-I", lib, "-e", watchdog_script)
    replaced = false
    setter = Thread.new do
      sleep 0.1
      Ferro::Arboard::Clipboard.new.set_text("replacement text")
      replaced = true
    end
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    clipboard.set.wait.text("initial text")

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 30, "only the watchdog ended the wait"
    setter.join
    assert replaced
  ensure
    Process.kill(:KILL, watchdog) if watchdog
    Process.wait(watchdog) if watchdog
  end

  #--
  # SPDX-SnippetEnd
  #++

  # A write that waits once returns after another program reads it
  # (src/platform/linux/x11.rs:293-296). On X11 a read from this process is
  # served without a request (x11.rs:307-308), so a subprocess reads. On
  # Wayland arboard copies in the background unless it waits forever
  # (src/platform/linux/wayland.rs:63-68), and wl-clipboard-rs serves the
  # one request from a thread of its own (wl-clipboard-rs 0.9.4
  # src/copy.rs:1043-1050), so the write returns at once there.
  #
  # The order is proven without a clock. A second Clipboard polls until it
  # reads the text; the setter must still be waiting then. The probe owns
  # the selection first, so each of its reads is served in process
  # (x11.rs:307-308), never as another program's request: a read made
  # while ownership changes hands would be served over X and end the wait.
  # Only the subprocess's read may end the wait. A watchdog process
  # replaces the text after 30 seconds, so a wait that nothing ended cannot
  # hang the suite; it prints a mark first, so the mark is there by the
  # time its write could wake the setter, and the test fails on it. A
  # narrow window inside arboard (x11.rs:258-286) remains between the text
  # becoming readable and the setter starting to wait; the subprocess's
  # startup covers it.
  def test_wait_once_returns_when_this_session_lets_it
    if ClipboardSuite.wayland?
      assert_wait_once_returns_before_any_read
    else
      assert_wait_once_returns_after_another_program_reads_the_text
    end
  end

  private def assert_wait_once_returns_before_any_read
    setter = Thread.new { clipboard.set.wait_once.text("served once") }

    assert setter.join(10), "wait_once waited for a read, which Wayland does not ask of it"
  ensure
    if setter&.alive?
      # As arboard's own wait test does, another clipboard ends the wait.
      Ferro::Arboard::Clipboard.new.set_text("released")
      setter.join(10)
    end
  end

  private def assert_wait_once_returns_after_another_program_reads_the_text
    lib = File.expand_path("../../lib", __dir__)
    fired, marker = IO.pipe
    watchdog_script = %(sleep 30; puts "fired"; $stdout.flush; require "ferro/arboard"; Ferro::Arboard::Clipboard.new.set_text("watchdog"))
    watchdog = spawn(RbConfig.ruby, "-I", lib, "-e", watchdog_script, out: marker)
    marker.close
    probe = Ferro::Arboard::Clipboard.new
    probe.set_text("probe owns the selection")
    setter = Thread.new { clipboard.set.wait_once.text("served once") }
    Thread.pass until (probe.get_text rescue nil) == "served once" # rubocop:disable Style/RescueModifier

    assert_predicate setter, :alive?, "wait_once returned before anything else read the text"
    reader = %(require "ferro/arboard"; print Ferro::Arboard::Clipboard.new.get_text)
    assert_equal "served once", IO.popen([RbConfig.ruby, "-I", lib, "-e", reader], &:read)
    setter.join
    Process.kill(:KILL, watchdog)
    Process.wait(watchdog)

    assert_empty fired.read, "only the watchdog ended the wait"
  ensure
    if watchdog
      begin
        Process.kill(:KILL, watchdog)
        Process.wait(watchdog)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end
    end
    fired&.close
  end

  # arboard's daemonize example (examples/daemonize.rs): a program that
  # copies and exits hands the text to a process that writes it with wait,
  # and that process serves it to other programs until one takes the
  # clipboard, then exits. Here this process is the other program. Each
  # wait has a bound, which only a failing run reaches.
  def test_a_process_that_waits_serves_its_text_until_another_program_takes_the_clipboard
    lib = File.expand_path("../../lib", __dir__)
    script = %(require "ferro/arboard"; Ferro::Arboard::Clipboard.new.set.wait.text("Hello, world!"))
    daemon = spawn(RbConfig.ruby, "-I", lib, "-e", script, in: File::NULL, out: File::NULL, chdir: "/")
    exited = Process.detach(daemon)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
    until (clipboard.get_text rescue nil) == "Hello, world!" # rubocop:disable Style/RescueModifier
      flunk "the waiting process never served its text" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      Thread.pass
    end

    # A process that did not wait is already on its way out when this one
    # first reads its text: dropping its clipboard waits up to 100 ms for a
    # clipboard manager (arboard src/platform/linux/x11.rs:790), then it
    # exits. Half a second later only a process that waits still serves.
    sleep 0.5

    assert_predicate exited, :alive?, "the waiting process exited before anything took the clipboard"
    assert_equal "Hello, world!", clipboard.get_text
    clipboard.set_text("taken")

    assert exited.join(30), "the waiting process still waits after this one took the clipboard"
    assert_predicate exited.value, :success?
  ensure
    if exited&.alive?
      Process.kill(:KILL, daemon)
      exited.join
    end
  end

  # With nothing to take the clipboard first, a write with a deadline half a
  # second ahead serves it until the deadline, and one with a deadline
  # already past returns at once (src/platform/linux/x11.rs:288-291). Through
  # Wayland's protocol arboard copies in the background unless it waits
  # forever (src/platform/linux/wayland.rs:63-68), so both return at once.
  def test_a_deadline_ahead_waits_for_it_and_a_past_one_returns_at_once
    clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    started = clock.call
    clipboard.set.wait_until(started + 0.5).text("until the deadline")
    ahead = clock.call - started
    started = clock.call
    clipboard.set.wait_until(started - 1).text("no waiting")
    past = clock.call - started

    if ClipboardSuite.wayland?
      assert_operator ahead, :<, 0.4, "the write waited, which Wayland does not ask of it"
    else
      assert_operator ahead, :>=, 0.4, "the write returned before its deadline"
    end
    assert_operator past, :<, 0.4, "the write waited for a deadline already past"
  end

  # Rust code cannot build an Instant for these: it panics, and Ruby
  # raises RangeError with the panic's text (ext/ferro_arboard/src/lib.rs,
  # deadline_refusals_carry_the_panics_text), where the deadline is given,
  # as Rust panics where it builds the Instant. The builder is still good.
  def test_a_deadline_an_instant_cannot_hold_raises_range_error_at_wait_until
    too_big = "cannot convert float seconds to Duration: value is either too big or NaN"
    {
      Float::NAN => too_big,
      Float::INFINITY => too_big,
      -Float::INFINITY => too_big,
      -1.0e19 => "overflow when subtracting duration from instant",
      1.0e19 => "overflow when adding duration to instant",
    }.each do |deadline, message|
      set = clipboard.set
      error = assert_raises(RangeError, deadline.to_s) { set.wait_until(deadline) }

      assert_equal message, error.message
      set.text("still usable")
      assert_equal "still usable", clipboard.get_text
    end
  end

  # A refused deadline leaves the one the builder held before.
  def test_a_refused_deadline_leaves_the_earlier_wait
    set = clipboard.set.wait_until(Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1)
    assert_raises(RangeError) { set.wait_until(Float::NAN) }
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    set.text("no waiting")

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.4
  end

  # arboard's wait_until takes an Instant (src/platform/linux/mod.rs:344);
  # any Numeric number of seconds on the monotonic clock stands for one
  # (docs/contributors/design/translation.md, the Duration row).
  def test_wait_until_takes_any_numeric
    error = assert_raises(TypeError) { clipboard.set.wait_until("soon") }
    assert_equal "wrong argument type String (expected Numeric)", error.message

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    [now.floor - 1, Rational(now.floor - 1), now - 1].each do |past|
      set = clipboard.set
      assert_same set, set.wait_until(past)
      set.text("no waiting")
    end
  end

  def test_a_consumed_builder_refuses_the_linux_options
    clipboard.set_text("read once")
    get = clipboard.get
    get.clipboard(kinds::Clipboard).text
    set = clipboard.set
    set.clipboard(kinds::Primary).text("once")
    clear = clipboard.clear_with
    clear.clipboard(kinds::Primary)

    assert_raises(IOError) { get.clipboard(kinds::Primary) }
    %i[wait wait_once exclude_from_history].each do |option|
      error = assert_raises(IOError, option.to_s) { set.public_send(option) }
      assert_equal "Ferro::Arboard::Set consumed by Set#text", error.message
    end
    assert_raises(IOError) { set.wait_until(0) }
    assert_raises(IOError) { set.clipboard(kinds::Clipboard) }
    error = assert_raises(IOError) { clear.clipboard(kinds::Primary) }
    assert_equal "Ferro::Arboard::Clear consumed by ClearExtLinux#clipboard", error.message
    assert_raises(IOError) { clear.default }
  end

  def test_clear_with_a_selection_clears_only_it
    clipboard.set.clipboard(kinds::Clipboard).text("kept")
    clipboard.set.clipboard(kinds::Primary).text("cleared")

    clipboard.clear_with.clipboard(kinds::Primary)

    assert_equal "kept", clipboard.get.clipboard(kinds::Clipboard).text
    assert_raises(Ferro::Arboard::Error::ContentNotAvailable) { clipboard.get.clipboard(kinds::Primary).text }
  end

  # Wayland has no Secondary selection, so arboard refuses it
  # (src/platform/linux/wayland.rs:30-54), where X11 serves it
  # (src/platform/linux/mod.rs:132-149). Which one speaks is the build's and
  # the session's: a build with wayland-data-control on a Wayland session
  # takes Wayland, and any other build, on a Wayland session too, speaks X11
  # (through Xwayland there), so its round trip shows which protocol served
  # it.
  def test_the_secondary_selection_is_served_only_by_the_protocol_that_has_it
    if ClipboardSuite.wayland?
      calls = {
        get: -> { clipboard.get.clipboard(kinds::Secondary).text },
        set: -> { clipboard.set.clipboard(kinds::Secondary).text("x") },
        clear: -> { clipboard.clear_with.clipboard(kinds::Secondary) },
      }

      calls.each do |name, call|
        error = assert_raises(Ferro::Arboard::Error::ClipboardNotSupported, name.to_s, &call)
        assert_equal NOT_SUPPORTED, error.message
      end
    else
      clipboard.set.clipboard(kinds::Secondary).text("served by X11")

      assert_equal "served by X11", clipboard.get.clipboard(kinds::Secondary).text
    end
  end

  def test_a_selection_must_be_a_kind
    error = assert_raises(TypeError) { clipboard.get.clipboard(:Primary) }

    assert_equal "wrong argument type Symbol (expected Ferro::Arboard::LinuxClipboardKind)", error.message
  end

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

  # How long a collection may last and still not have waited for a
  # clipboard manager: arboard waits 100 ms for one that never answers
  # (src/platform/linux/x11.rs:787-797).
  MANAGER_WAIT = 0.1

  # On X11, dropping a process's last clipboard offers its contents to a
  # clipboard manager and waits up to 100 ms for it (src/platform/linux/
  # x11.rs:770-797). Ruby drops a clipboard as it frees it during a garbage
  # collection, holding the global VM lock, so the gem drops it on a thread
  # of its own (docs/contributors/design/gems/arboard.md, "A clipboard's
  # lifetime"). A child process here leaves its only clipboard to the
  # collector while a manager that never answers waits; the collection that
  # frees it must not last the 100 ms.
  #
  # The bound is one-sided. Without the thread, that collection lasts the
  # whole wait and more, since the manager never answers, so it is never
  # shorter than MANAGER_WAIT. With it, the collection takes milliseconds
  # on an idle machine and as long as the machine's load makes it, which
  # may pass MANAGER_WAIT. So one collection under the bound proves the
  # collector did not wait, and a slow one proves nothing. The test asks
  # for a collection under the bound from a few children in turn, each with
  # a clipboard of its own, and fails only if none gives one.
  def test_dropping_the_last_clipboard_waits_for_the_manager_off_the_collector
    skip "only X11 hands the contents to a clipboard manager" unless X11Events.x11?

    collections = []
    5.times do
      collections << seconds_to_collect_the_last_clipboard
      break if collections.last < MANAGER_WAIT
    end

    assert_operator collections.last, :<, MANAGER_WAIT,
      "every collection that freed the clipboard waited for the clipboard manager: #{collections}"
  end

  # The seconds the collection takes that frees the only clipboard of a
  # child process, while a clipboard manager that never answers is asked
  # for it. A collection may miss the clipboard, so the child collects until
  # the manager was asked, five times at most.
  private def seconds_to_collect_the_last_clipboard
    lib = File.expand_path("../../lib", __dir__)
    script = <<~RUBY
      require "ferro/arboard"
      $stdout.sync = true
      Thread.new { Ferro::Arboard::Clipboard.new.set_text("dropped by the collector") }.join
      $stdin.each_line do
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        GC.start
        puts Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      end
    RUBY
    with_clipboard_manager("stall") do |manager|
      IO.popen([RbConfig.ruby, "-I", lib, "-e", script], "r+") do |child|
        collected = Array.new(5) do
          child.puts
          seconds = Float(child.gets)
          break seconds if manager.wait_readable(1)
        end

        assert_kind_of Float, collected, "no collection freed the clipboard"
        assert_equal "asked for SAVE_TARGETS", manager.gets(chomp: true)
        collected
      end
    end
  end

  # A process that exits frees its last clipboard, and its contents reach a
  # clipboard manager as arboard's drop hands them over: the gem's drop on a
  # thread of its own must still run to its end before the process does
  # (ruby_vm_at_exit in ext/ferro_arboard/src/lib.rs). The manager reads
  # the contents 50 ms after it is asked, by when a process that did not
  # wait would be gone, and its selection with it.
  def test_contents_reach_a_clipboard_manager_when_the_program_exits
    skip "only X11 hands the contents to a clipboard manager" unless X11Events.x11?
    lib = File.expand_path("../../lib", __dir__)
    with_clipboard_manager("take") do |manager|
      assert system(RbConfig.ruby, "-I", lib, "-e", %(require "ferro/arboard"; Ferro::Arboard::Clipboard.new.set_text("handed over at exit")))

      assert_equal ["asked for SAVE_TARGETS", "handed over at exit"], lines_of(manager)
    end
  end

  # SetExtLinux#exclude_from_history offers one more type beside the
  # contents, x-kde-passwordManagerHint, holding "secret", which KDE's
  # clipboard manager reads to keep the contents out of its history
  # (src/platform/linux/mod.rs:16-18; x11.rs:958-965; wayland.rs:54-60).
  # Another program reads it back: on X11 a child asks for the selection's
  # TARGETS and for the hint through Xlib, and through Wayland's protocol
  # wl-paste does.
  KDE_HINT = "x-kde-passwordManagerHint"

  def test_exclude_from_history_offers_the_kde_password_manager_hint
    clipboard.set.text("kept in history")

    refute_includes offered_types, KDE_HINT

    clipboard.set.exclude_from_history.text("kept out of history")

    assert_includes offered_types, KDE_HINT
    assert_equal "secret", offered(KDE_HINT)
  end

  # Reads the Clipboard selection's +target+ in a child process through
  # Xlib, with Fiddle: the atom names for TARGETS, one a line, or the bytes
  # of any other type.
  X11_READ = <<~RUBY
    require "fiddle"
    require "fiddle/import"

    module Xlib
      extend Fiddle::Importer
      dlload "libX11.so.6"
      extern "void* XOpenDisplay(char*)"
      extern "unsigned long XInternAtom(void*, char*, int)"
      extern "unsigned long XDefaultRootWindow(void*)"
      extern "unsigned long XCreateSimpleWindow(void*, unsigned long, int, int, unsigned int, unsigned int, unsigned int, unsigned long, unsigned long)"
      extern "int XConvertSelection(void*, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long)"
      extern "int XFlush(void*)"
      extern "int XPending(void*)"
      extern "int XNextEvent(void*, void*)"
      extern "int XGetWindowProperty(void*, unsigned long, unsigned long, long, long, int, unsigned long, void*, void*, void*, void*, void*)"
      extern "char* XGetAtomName(void*, unsigned long)"
    end

    display = Xlib.XOpenDisplay(nil)
    abort "no X display" if display.to_i.zero?
    atom = ->(name) { Xlib.XInternAtom(display, name, 0) }
    window = Xlib.XCreateSimpleWindow(display, Xlib.XDefaultRootWindow(display), 0, 0, 1, 1, 0, 0, 0)
    property = atom.("FERRO_ARBOARD_READ")
    Xlib.XConvertSelection(display, atom.("CLIPBOARD"), atom.(ARGV.fetch(0)), property, window, 0)
    Xlib.XFlush(display)
    event = Fiddle::Pointer.malloc(192, Fiddle::RUBY_FREE)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
    until Xlib.XPending(display).positive? && Xlib.XNextEvent(display, event).zero? && event[0, 4].unpack1("l") == 31
      abort "no SelectionNotify within 10 seconds" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.01
    end
    # An XSelectionEvent's property, at byte 56 on a 64-bit system, is
    # None when the owner refused the target.
    exit if event[56, 8].unpack1("Q").zero?
    slots = Array.new(5) { Fiddle::Pointer.malloc(8, Fiddle::RUBY_FREE) }
    Xlib.XGetWindowProperty(display, window, property, 0, 65_536, 1, 0, *slots)
    _type, format, count, _after, data = slots
    count = count[0, 8].unpack1("Q")
    bytes = Fiddle::Pointer.new(data[0, 8].unpack1("Q"))
    if format[0, 4].unpack1("l") == 32
      puts bytes[0, count * 8].unpack("Q*").map { |name| Fiddle::Pointer.new(Xlib.XGetAtomName(display, name).to_i).to_s }
    else
      $stdout.write(bytes[0, count])
    end
  RUBY

  # What another program reads of +type+ from the Clipboard selection.
  private def offered(type)
    if ClipboardSuite.wayland?
      IO.popen(["wl-paste", "--no-newline", "--type", type], &:read)
    else
      IO.popen([RbConfig.ruby, "-e", X11_READ, type], &:read)
    end
  end

  # The types the Clipboard selection offers, as another program lists them.
  private def offered_types
    if ClipboardSuite.wayland?
      IO.popen(["wl-paste", "--list-types"], &:read).lines(chomp: true)
    else
      offered("TARGETS").lines(chomp: true)
    end
  end
end
