# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Get, Set, and Clear: arboard's builders, holding their clipboard
# (doc/contributors/design/gems/arboard.md, "Builders").
class TestBuilders < Minitest::Test
  include ClipboardSuite

  def test_the_builders_come_only_from_a_clipboard
    [Ferro::Arboard::Get, Ferro::Arboard::Set, Ferro::Arboard::Clear].each do |builder|
      assert_raises(NoMethodError) { builder.new(clipboard) }
    end
    assert_instance_of Ferro::Arboard::Get, clipboard.get
    assert_instance_of Ferro::Arboard::Set, clipboard.set
    assert_instance_of Ferro::Arboard::Clear, clipboard.clear_with
  end

  # arboard 3.7.0's Get, Set, and Clear derive nothing (src/lib.rs:183,
  # :222, :268), so no Rust caller can copy one, and a Ruby copy would be a
  # second builder over the same clipboard that has not been used up
  # (doc/contributors/design/translation.md).
  def test_a_builder_refuses_a_copy
    {
      clipboard.get => "arboard's Get is not Clone",
      clipboard.set => "arboard's Set is not Clone",
      clipboard.clear_with => "arboard's Clear is not Clone",
    }.each do |builder, reason|
      expected = "can't copy #{builder.class}: #{reason}"

      assert_equal expected, assert_raises(TypeError) { builder.dup }.message
      assert_equal expected, assert_raises(TypeError) { builder.clone }.message
      assert_equal expected, assert_raises(TypeError) { builder.clone(freeze: false) }.message
    end
  end

  # arboard's Clipboard is not Clone (src/lib.rs:70), and a Rust caller
  # cannot copy one, so Ruby cannot either: the class has no allocator, and
  # Ruby raises TypeError for a copy, as for any object it cannot allocate
  # (doc/contributors/design/translation.md, the row for a value of a type
  # that implements neither Copy nor Clone).
  def test_a_clipboard_refuses_a_copy
    expected = "allocator undefined for Ferro::Arboard::Clipboard"

    assert_equal expected, assert_raises(TypeError) { clipboard.dup }.message
    assert_equal expected, assert_raises(TypeError) { clipboard.clone }.message
    assert_equal expected, assert_raises(TypeError) { clipboard.clone(freeze: false) }.message
  end

  def test_get_and_set_text
    clipboard.set.text("through the builder")

    assert_equal "through the builder", clipboard.get.text
  end

  # arboard's terminal methods take self (src/lib.rs:189-212, :227-263,
  # :275; ClearExtLinux::clipboard, src/platform/linux/mod.rs:452-456), so
  # a builder works once. Here a used builder raises IOError, as a closed
  # IO does (doc/contributors/design/translation.md).
  def test_a_get_is_consumed_by_its_terminal_method
    get = clipboard.get
    clipboard.set_text("first")
    assert_equal "first", get.text

    %i[text html image file_list].each do |terminal|
      error = assert_raises(IOError, terminal.to_s) { get.public_send(terminal) }
      assert_equal "Ferro::Arboard::Get consumed by Get#text", error.message
    end
  end

  def test_a_set_is_consumed_by_its_terminal_method
    set = clipboard.set
    set.text("first")

    error = assert_raises(IOError) { set.text("second") }
    assert_equal "Ferro::Arboard::Set consumed by Set#text", error.message
    assert_raises(IOError) { set.html("<b>x</b>", nil) }
    assert_raises(IOError) { set.image(Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: "\x00" * 4)) }
    assert_raises(IOError) { set.file_list([__FILE__]) }
    assert_raises(IOError) { set.exclude_from_history }
    assert_equal "first", clipboard.get_text
  end

  # Rust's compiler refuses a wrong argument and nothing is consumed, so
  # a terminal method that raises TypeError for its argument leaves the
  # builder as it was.
  def test_a_set_whose_terminal_method_refuses_its_argument_is_not_consumed
    set = clipboard.set
    image = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: "\x00" * 4)

    assert_raises(TypeError) { set.text(1) }
    assert_raises(TypeError) { set.html(1, nil) }
    assert_raises(TypeError) { set.html("<b>x</b>", 1) }
    assert_raises(TypeError) { set.image(:image) }
    assert_raises(TypeError) { set.image(Ferro::Arboard::ImageData.new(width: 1.5, height: 1, bytes: image.bytes)) }
    assert_raises(TypeError) { set.image(Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: 4)) }
    assert_raises(TypeError) { set.file_list("README.rdoc") }
    assert_raises(TypeError) { set.file_list([1]) }
    set.text("used once")

    assert_equal "used once", clipboard.get_text
    assert_raises(IOError) { set.text("twice") }
  end

  # A used Set raises IOError whatever the argument, as before a Set checked
  # its arguments.
  def test_a_used_set_raises_io_error_before_it_checks_an_argument
    set = clipboard.set
    set.text("used")

    assert_raises(IOError) { set.text(1) }
    assert_raises(IOError) { set.html(1, nil) }
    assert_raises(IOError) { set.image(:image) }
    assert_raises(IOError) { set.file_list("README.rdoc") }
  end

  def test_a_clear_is_consumed_by_its_terminal_method
    clipboard.set_text("cleared")
    clear = clipboard.clear_with
    clear.default

    # No text is set after the clear: on X11 the clear's late SelectionClear
    # event can drop it (Clipboard#clear).
    error = assert_raises(IOError) { clear.default }
    assert_equal "Ferro::Arboard::Clear consumed by Clear#default", error.message
    assert_no_text
  end

  # Rust consumes the builder whatever the terminal method returns.
  def test_a_terminal_method_that_raises_still_consumes_its_builder
    clipboard.clear
    get = clipboard.get

    assert_raises(Ferro::Arboard::Error::ContentNotAvailable) { get.text }
    error = assert_raises(IOError) { get.html }
    assert_equal "Ferro::Arboard::Get consumed by Get#text", error.message
  end

  def test_each_clipboard_call_builds_a_fresh_builder
    clipboard.set_text("first")
    clipboard.set_text("second")

    assert_equal "second", clipboard.get_text
    assert_equal "second", clipboard.get_text
  end

  def test_set_html_through_the_builder_sets_alt_text
    clipboard.set.html("<i>rich</i>", "rich")

    assert_equal "rich", clipboard.get.text
  end

  def test_set_image_through_the_builder
    pixel = [1, 2, 3, 255].pack("C*")
    clipboard.set.image(Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: pixel))

    assert_equal({ width: 1, height: 1, bytes: pixel }, clipboard.get.image.to_h)
  end

  def test_clear_with_default_empties_the_clipboard
    clipboard.set_text("to be cleared")

    clipboard.clear_with.default

    assert_no_text
  end

  def test_exclude_from_history_returns_the_set_on_every_platform
    set = clipboard.set

    assert_same set, set.exclude_from_history
    set.text("hidden from history")
    assert_equal "hidden from history", clipboard.get_text
  end

  # Reads the pasteboard's types with AppKit, to see what arboard wrote.
  private def pasteboard_types
    script = 'ObjC.import("AppKit"); $.NSPasteboard.generalPasteboard.types.js.map(t => t.js).join("\n")'
    IO.popen(["osascript", "-l", "JavaScript", "-e", script], err: File::NULL, &:read).split("\n")
  end

  # arboard marks excluded contents with org.nspasteboard.ConcealedType
  # (src/platform/osx.rs:410-422), a type of NSPasteboard, which only macOS
  # has to read it back.
  def test_macos_exclude_from_history_conceals_the_contents
    skip_unless_platform(:macos)

    clipboard.set.text("visible")
    refute_includes pasteboard_types, "org.nspasteboard.ConcealedType"

    clipboard.set.exclude_from_history.text("concealed")
    assert_includes pasteboard_types, "org.nspasteboard.ConcealedType"
  end
end
