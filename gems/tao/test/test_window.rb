# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# WindowId, WindowBuilder, WindowEvent, and the window's Event variants, as
# tao defines them (tao 0.38.0 src/window.rs:104-136, src/event.rs:52-171,
# :310-511), with no window opened: the desktop tests open one.
class TestWindow < Minitest::Test
  include TaoSuite

  WindowId = Ferro::Tao::WindowId
  WindowBuilder = Ferro::Tao::WindowBuilder
  WindowEvent = Ferro::Tao::WindowEvent
  Event = Ferro::Tao::Event
  DeviceId = Ferro::Tao::DeviceId
  Dpi = Ferro::Tao::Dpi

  # What each system's WindowId::dummy holds (tao 0.38.0
  # src/platform_impl/linux/window.rs:42-46, macos/window.rs:34-38,
  # windows/mod.rs:138-142).
  DUMMY = { linux: "WindowId(WindowId(4294967295))", macos: "WindowId(Id(0))", windows: "WindowId(WindowId(0))" }.freeze

  def test_a_dummy_window_id_equals_itself
    assert_equal WindowId.dummy, WindowId.dummy
    assert WindowId.dummy.eql?(WindowId.dummy)
    assert_equal WindowId.dummy.hash, WindowId.dummy.hash
    assert_equal 0, WindowId.dummy <=> WindowId.dummy
    assert_equal DUMMY.fetch(PLATFORM), WindowId.dummy.debug
  end

  def test_a_window_id_is_copy_and_compares_only_with_window_ids
    id = WindowId.dummy

    assert_same id, id.dup
    assert_same id, id.clone
    assert_raises(ArgumentError) { id.clone(freeze: false) }
    assert_nil id <=> DeviceId.dummy
    refute_equal id, DeviceId.dummy
    assert_raises(TypeError) { id.max(DeviceId.dummy) }
  end

  def test_a_builder_replays_its_setters_on_taos_builder
    builder = WindowBuilder.new.with_title("Ferro").with_visible(false).with_inner_size(Dpi::LogicalSize.new(320.0, 240.0))

    assert_match(/\AWindowBuilder \{ window: WindowAttributes \{ /, builder.debug)
    assert_includes builder.debug, 'title: "Ferro"'
    assert_includes builder.debug, "visible: false"
    assert_includes builder.debug, "inner_size: Some(Logical(LogicalSize { width: 320.0, height: 240.0 }))"
    assert_equal WindowBuilder.new.debug, WindowBuilder.default.debug
  end

  def test_a_builder_copy_shares_nothing
    builder = WindowBuilder.new.with_title("first")
    copy = builder.dup.with_title("second")

    assert_includes builder.debug, 'title: "first"'
    assert_includes copy.debug, 'title: "second"'
  end

  def test_a_builders_setters_take_their_types
    assert_raises(TypeError) { WindowBuilder.new.with_title(:Ferro) }
    assert_raises(TypeError) { WindowBuilder.new.with_visible(nil) }
    assert_raises(TypeError) { WindowBuilder.new.with_inner_size([320, 240]) }
  end

  def test_build_takes_an_event_loop_window_target
    error = assert_raises(TypeError) { WindowBuilder.new.build(Object.new) }
    assert_equal "wrong argument type Object (expected Ferro::Tao::EventLoopWindowTarget)", error.message
    assert_raises(TypeError) { Ferro::Tao::Window.new(nil) }
  end

  def test_window_events_compare_by_variant_and_field
    size = Dpi::PhysicalSize.new(800, 600)

    assert_equal WindowEvent::Resized.new(size), WindowEvent::Resized.new(Dpi::PhysicalSize.new(800, 600))
    refute_equal WindowEvent::Resized.new(size), WindowEvent::Moved.new(Dpi::PhysicalPosition.new(800, 600))
    assert_equal WindowEvent::CursorEntered.new(device_id: DeviceId.dummy),
      WindowEvent::CursorEntered.new(device_id: DeviceId.dummy)
    refute_equal WindowEvent::CursorEntered.new(device_id: DeviceId.dummy),
      WindowEvent::CursorLeft.new(device_id: DeviceId.dummy)
    assert_predicate WindowEvent::Focused.new(true), :frozen?
    assert_kind_of WindowEvent, WindowEvent::CloseRequested
  end

  def test_window_events_match_as_rusts_patterns_do
    case WindowEvent::Resized.new(Dpi::PhysicalSize.new(800, 600))
    in WindowEvent::Resized[Dpi::PhysicalSize => size] then assert_equal 800, size.width
    end
    case WindowEvent::CursorLeft.new(device_id: DeviceId.dummy)
    in WindowEvent::CursorLeft(device_id:) then assert_equal DeviceId.dummy, device_id
    end
  end

  # The texts that ext/ferro_tao/src/raw.rs's
  # the_window_event_texts_the_ruby_side_copies_are_taos pins.
  def test_debug_is_taos_text
    assert_equal "Resized(PhysicalSize { width: 800, height: 600 })",
      WindowEvent::Resized.new(Dpi::PhysicalSize.new(800, 600)).debug
    assert_equal "Moved(PhysicalPosition { x: -8, y: 30 })", WindowEvent::Moved.new(Dpi::PhysicalPosition.new(-8, 30)).debug
    assert_equal "Focused(true)", WindowEvent::Focused.new(true).debug
    assert_equal "CloseRequested", WindowEvent::CloseRequested.debug
    assert_equal "CursorEntered { device_id: #{DeviceId.dummy.debug} }",
      WindowEvent::CursorEntered.new(device_id: DeviceId.dummy).debug
    assert_equal "CursorLeft { device_id: #{DeviceId.dummy.debug} }",
      WindowEvent::CursorLeft.new(device_id: DeviceId.dummy).debug
    assert_equal "RedrawRequested(#{WindowId.dummy.debug})", Event::RedrawRequested.new(WindowId.dummy).debug
  end

  def test_window_events_take_their_types
    assert_raises(TypeError) { WindowEvent::Resized.new(Dpi::PhysicalSize.new(1.5, 2.5)) }
    assert_raises(TypeError) { WindowEvent::Moved.new(Dpi::PhysicalSize.new(1, 2)) }
    assert_raises(TypeError) { WindowEvent::Focused.new(nil) }
    assert_raises(TypeError) { WindowEvent::CursorEntered.new(device_id: nil) }
    assert_raises(TypeError) { WindowEvent::CursorLeft.new(device_id: WindowId.dummy) }
    assert_raises(TypeError) { Event::RedrawRequested.new(DeviceId.dummy) }
  end

  # What tao hands the loop for a window's event, as the native layer gives
  # it (ext/ferro_tao/src/raw.rs, window and window_event).
  def test_the_loop_reads_a_window_event_from_the_native_layer
    native_id = WindowId.dummy.__send__(:native)
    event = Event.__send__(:from_native,
      [:WindowEvent, nil, false, nil, [native_id, [:Resized, 640, 480, false, nil, "Resized(..)"], "WindowEvent { .. }"]])

    assert_equal WindowId.dummy, event.window_id
    assert_equal WindowEvent::Resized.new(Dpi::PhysicalSize.new(640, 480)), event.event
    assert_equal "WindowEvent { .. }", event.debug
    assert_equal Event::RedrawRequested.new(WindowId.dummy),
      Event.__send__(:from_native, [:RedrawRequested, nil, false, nil, [native_id, nil, "RedrawRequested(..)"]])
    assert_same WindowEvent::Destroyed, WindowEvent.__send__(:from_native, [:Destroyed, 0, 0, false, nil, "Destroyed"])
    assert_equal WindowEvent::Focused.new(false),
      WindowEvent.__send__(:from_native, [:Focused, 0, 0, false, nil, "Focused(false)"])
    assert_equal WindowEvent::Moved.new(Dpi::PhysicalPosition.new(3, 4)),
      WindowEvent.__send__(:from_native, [:Moved, 3, 4, false, nil, "Moved(..)"])
  end

  def test_the_loop_refuses_a_variant_it_does_not_know
    assert_raises(ArgumentError) { WindowEvent.__send__(:from_native, [:Nothing, 0, 0, false, nil, "Nothing"]) }
    assert_raises(ArgumentError) { Event.__send__(:from_native, [:WindowEvent, nil, false, nil, nil]) }
    assert_raises(ArgumentError) { Event.__send__(:from_native, [:RedrawRequested, nil, false, nil, nil]) }
    assert_raises(ArgumentError) do
      Event.__send__(:from_native, [:WindowEvent, nil, false, nil, [WindowId.dummy.__send__(:native), nil, ""]])
    end
  end

  def test_the_loop_reads_the_cursors_device
    native_id = DeviceId.dummy.__send__(:native)

    assert_equal WindowEvent::CursorEntered.new(device_id: DeviceId.dummy),
      WindowEvent.__send__(:from_native, [:CursorEntered, 0, 0, false, native_id, "CursorEntered { .. }"])
    assert_equal WindowEvent::CursorLeft.new(device_id: DeviceId.dummy),
      WindowEvent.__send__(:from_native, [:CursorLeft, 0, 0, false, native_id, "CursorLeft { .. }"])
  end
end
