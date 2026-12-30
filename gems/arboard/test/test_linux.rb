# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "io/wait"
require "socket"

# The gem defines LinuxClipboardKind and opens X11 or Wayland on Linux only,
# so the file runs there and nowhere else.
return unless ClipboardSuite::PLATFORM == :linux

# The Linux values arboard compiles, and a clipboard with no display server
# at all, which opens nothing. desktop/test_linux.rb has the selection and
# wait tests ported from arboard.
class TestLinux < Minitest::Test
  include ClipboardSuite

  private def kinds
    Ferro::Arboard::LinuxClipboardKind
  end

  # With no display server, arboard's X11 connection fails with an Unknown
  # error (src/platform/linux/x11.rs:139-145). A subprocess without
  # WAYLAND_DISPLAY or DISPLAY opens the clipboard, so the suite's own keeps
  # its display.
  def test_no_display_server_raises_unknown
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "ferro/arboard"
      begin
        Ferro::Arboard::Clipboard.new
      rescue Ferro::Arboard::Error::Unknown => e
        puts e.description, e.message
      end
    RUBY
    output = IO.popen({ "WAYLAND_DISPLAY" => nil, "DISPLAY" => nil }, [RbConfig.ruby, "-I", lib, "-e", child_script(script)], &:read)

    description = "X11 server connection timed out because it was unreachable"
    assert_equal [description, "Unknown error while interacting with the clipboard: #{description}"],
      output.lines(chomp: true)
  end

  # Opening a clipboard on X11 connects to the server and waits for its
  # answer (arboard src/platform/linux/x11.rs:139-172), which a server that
  # never answers makes last for as long as the connection stays open. This
  # test is that server: it accepts the connection on the TCP port of a
  # display (6000 plus its number), says nothing for a second, and closes
  # it, which ends the wait with Unknown. Meanwhile a thread in the child
  # notes the time every hundredth of a second, which it can do in the
  # middle of that second only if Clipboard.new released Ruby's global VM
  # lock: held, it stops every other thread for the whole wait. Comparing
  # how far the thread counted with an idle stretch instead failed on a
  # loaded machine, where the thread gets less of the processor. It opens
  # no display, so it is no desktop test.
  def test_opening_a_clipboard_lets_other_threads_run_while_the_server_answers
    server, display = listen_as_an_x_server
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "ferro/arboard"
      clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      noted = [clock.call]
      Thread.new { loop { noted << clock.call if clock.call - noted.last >= 0.01 } }
      started = clock.call
      error = begin
        Ferro::Arboard::Clipboard.new
        nil
      rescue Ferro::Arboard::Error => e
        e.class.name
      end
      finished = clock.call
      puts error, finished - started, noted.count { |time| time > started + 0.3 && time < finished - 0.2 }
    RUBY
    child = IO.popen({ "WAYLAND_DISPLAY" => nil, "DISPLAY" => "127.0.0.1:#{display}" }, [RbConfig.ruby, "-I", lib, "-e", child_script(script)])
    flunk "the child never connected" unless server.wait_readable(30)
    connection = server.accept
    sleep 1
    connection.close
    error, waited, noted = child.read.lines(chomp: true)
    child.close

    assert_equal "Ferro::Arboard::Error::Unknown", error
    assert_operator Float(waited), :>=, 0.9, "Clipboard.new did not wait for the server"
    assert_predicate Integer(noted), :positive?, "no other thread ran while Clipboard.new waited"
  ensure
    server&.close
  end

  # A TCPServer on the port of a free X11 display number, and the number.
  private def listen_as_an_x_server
    (50..99).each do |display|
      return [TCPServer.new("127.0.0.1", 6000 + display), display]
    rescue Errno::EADDRINUSE
      next
    end
    flunk "no X11 display number from 50 to 99 has a free port"
  end

  def test_the_kinds_are_three_frozen_values
    refute_respond_to kinds::Primary, :to_sym, "arboard's enum has no such method"
    assert Ractor.shareable?(kinds::Primary)
    assert_raises(NoMethodError) { kinds.new(:Tertiary) }
  end

  # LinuxClipboardKind derives Debug (src/platform/linux/mod.rs:104), which
  # Rust formats; inspect stays Ruby's (docs/contributors/design/translation.md).
  def test_the_kinds_debug_as_arboards_variants
    assert_equal %w[Clipboard Primary Secondary], [kinds::Clipboard, kinds::Primary, kinds::Secondary].map(&:debug)
    assert_match(/\A#<Ferro::Arboard::LinuxClipboardKind[ :]/, kinds::Primary.inspect)
    refute_equal "Ferro::Arboard::LinuxClipboardKind::Primary", kinds::Primary.inspect
  end

  # The enum has no fields, so Rust code casts a selection to an integer
  # with `as u8`, by the order the variants are declared in
  # (src/platform/linux/mod.rs:104-122); the native layer casts it the same
  # way (linux_clipboard_kind_as_u8_counts_the_variants_from_zero).
  def test_to_i_answers_what_rust_casts_each_kind_to
    assert_equal [0, 1, 2], [kinds::Clipboard, kinds::Primary, kinds::Secondary].map(&:to_i)
  end

  # The three constants are the only kinds: Ruby cannot allocate a fourth,
  # and Marshal loads a dumped kind as the constant it was.
  def test_a_kind_loads_from_marshal_as_its_constant
    [kinds::Clipboard, kinds::Primary, kinds::Secondary].each do |kind|
      assert_same kind, Marshal.load(Marshal.dump(kind))
    end
    assert_raises(NoMethodError) { kinds.allocate }
    error = assert_raises(ArgumentError) { kinds.__send__(:_load, "Tertiary") }
    assert_equal 'no LinuxClipboardKind named "Tertiary"', error.message
  end

  # LinuxClipboardKind derives Copy and Clone (src/platform/linux/mod.rs:104),
  # so a Rust copy is the value itself, as the Copy row of
  # docs/contributors/design/translation.md has it.
  def test_a_copy_of_a_kind_is_the_kind
    [kinds::Clipboard, kinds::Primary, kinds::Secondary].each do |kind|
      assert_same kind, kind.dup
      assert_same kind, kind.clone
      assert_same kind, kind.clone(freeze: true)
      assert_same kind, kind.clone(freeze: nil)
      error = assert_raises(ArgumentError) { kind.clone(freeze: false) }
      assert_equal "can't unfreeze #{kinds}", error.message
    end
  end
end
