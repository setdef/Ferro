# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The events here are AppKit's, which only macOS has, so the file runs there
# and nowhere else.
return unless TaoSuite::PLATFORM == :macos

# Events that only tao builds, made as a person makes them: a mouse button,
# which tao hands over as a device event, and a click on the app's Dock icon,
# which it hands over as Reopen (tao 0.38.0
# src/platform_impl/macos/app.rs:92-122, app_delegate.rs:153-159). A Ruby
# program asks AppKit for each through Fiddle.
class TestMacosEvents < Minitest::Test
  include TaoSuite

  # Defines AppKit in the child, with .click, which puts a button's press in the
  # app's queue, and .reopen, which has the main thread's run loop tell the
  # app's delegate that a person reopened it, once tao's callback is done.
  # Each call keeps the GVL, since tao may call the loop's block inside it.
  APPKIT = <<~RUBY
    require "fiddle"
    require "fiddle/closure"
    module AppKit
      OBJC = Fiddle.dlopen("/usr/lib/libobjc.A.dylib")
      KIT = Fiddle.dlopen("/System/Library/Frameworks/AppKit.framework/AppKit")
      P, L, D, F = Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG, Fiddle::TYPE_DOUBLE, Fiddle::TYPE_FLOAT
      OTHER_MOUSE_DOWN = 25

      def self.function(name, *types)
        Fiddle::Function.new(OBJC[name], types, P, need_gvl: true)
      end

      def self.send(object, selector, types = [], *arguments)
        function("objc_msgSend", P, P, *types).call(object, function("sel_registerName", P).call(selector), *arguments)
      end

      def self.class_named(name)
        function("objc_getClass", P).call(name)
      end

      def self.app
        Fiddle::Pointer.new(KIT["NSApp"]).ptr
      end

      # An NSPoint is two doubles, which arm64 passes as two arguments.
      def self.click
        event = send(class_named("NSEvent"),
          "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:",
          [L, D, D, L, D, L, P, L, L, F], OTHER_MOUSE_DOWN, 0.0, 0.0, 0, 0.0, 0, nil, 0, 1, 1.0)
        send(app, "postEvent:atStart:", [P, Fiddle::TYPE_CHAR], event, 0)
      end

      def self.reopen
        @told = Fiddle::Closure::BlockCaller.new(Fiddle::TYPE_VOID, [P, P]) do
          send(send(app, "delegate"), "applicationShouldHandleReopen:hasVisibleWindows:", [P, Fiddle::TYPE_CHAR], app, 1)
        end
        klass = function("objc_allocateClassPair", P, P, Fiddle::TYPE_SIZE_T).call(class_named("NSObject"), "FerroTaoReopen", 0)
        function("class_addMethod", P, P, P, P).call(klass, function("sel_registerName", P).call("reopen"), @told, "v@:")
        function("objc_registerClassPair", P).call(klass)
        send(send(send(klass, "alloc"), "init"), "performSelectorOnMainThread:withObject:waitUntilDone:",
          [P, P, Fiddle::TYPE_CHAR], function("sel_registerName", P).call("reopen"), nil, 0)
      end
    end
  RUBY

  # Runs a loop until it has seen the event that +ask+ asks AppKit for and
  # +pattern+ matches, or ten seconds have passed, and answers what +script+
  # makes of it, as event.
  private def on_event(ask, pattern, script)
    answer_of(APPKIT + <<~RUBY)
      include Ferro::Tao
      event = nil
      asked = false
      stop = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
      EventLoop.new.run_return do |each|
        if each == Event::MainEventsCleared && !asked
          asked = true
          AppKit.#{ask}
        end
        event ||= each if each in #{pattern}
        event || Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop ? ControlFlow::Exit : ControlFlow::Poll
      end
      #{script}
    RUBY
  end

  # Ruby for what a value answers, to compare with what its copies answer. An
  # ElementState compares by identity, so a Marshal copy of a Button, which has
  # another, equals no other Button, and the test compares what the two show.
  ANSWERS = "-> (value) { [value.debug, value.deconstruct_keys(nil).transform_values { |each| each.respond_to?(:debug) ? each.debug : each }] }"

  def test_a_mouse_button_reaches_the_loop_as_a_device_event
    debug, button, shareable, copied = on_event("click", "Event::DeviceEvent(event: DeviceEvent::Button)", <<~RUBY)
      pressed = event.event
      copy = Marshal.load(Marshal.dump(pressed))
      answers = #{ANSWERS}
      [event.debug, [pressed.button, pressed.state.debug], Ractor.shareable?(pressed), answers.(copy) == answers.(pressed)]
    RUBY

    assert_equal "DeviceEvent { device_id: DeviceId(DeviceId), event: Button { button: #{button.first}, state: Pressed } }", debug
    assert_equal "Pressed", button.last
    assert shareable
    assert copied
  end

  def test_a_reopened_app_reaches_the_loop_as_reopen
    debug, shareable, copied = on_event("reopen", "Event::Reopen", <<~RUBY)
      copy = Marshal.load(Marshal.dump(event))
      answers = #{ANSWERS}
      [event.debug, Ractor.shareable?(event), [copy == event, answers.(copy) == answers.(event)]]
    RUBY

    assert_equal "Reopen { has_visible_windows: true }", debug
    assert shareable
    assert_equal [true, true], copied
  end
end
