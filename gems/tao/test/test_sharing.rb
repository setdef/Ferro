# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension loads once ferro-tao is loaded and fails
# without it: the system's loader gives it the copy of tao that ferro-tao put
# in the process, and it calls tao's code there. It takes each value ferro-tao
# made as tao's, and ferro-tao takes those it makes
# (gems/tao/docs/contributors/design.md, "A gem that uses ferro-tao").
# test/desktop/test_desktop_sharing.rb runs loops through it.
class TestSharing < Minitest::Test
  include TaoSuite

  # Runs +script+ in a child Ruby that requires each of +features+ first, and
  # answers its standard error and status.
  private def load_in_child(*features)
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    requires = features.map { |feature| "require #{feature.dump}" }.join("\n")
    _, errors, status = Open3.capture3(UNBUNDLED.merge("PATH" => TaoSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: requires)
    [errors, status]
  end

  # What +script+ answers in a child that has loaded the fixture's gem.
  private def with_dependent(script)
    answer_of("require #{DependentExtension.loader.dump}\ninclude Ferro::Tao\nD = FerroTaoDependent\n#{script}")
  end

  # ferro-tao's needed gems put every library but tao's in the process.
  def test_the_extension_without_ferro_tao_finds_no_tao
    errors, status = load_in_child(*NEEDED_FEATURES, File.join(DependentExtension.folder, "dependent"))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  def test_the_extension_loads_with_ferro_tao
    errors, status = load_in_child(DependentExtension.loader)

    assert_predicate status, :success?, errors
  end

  # The fixture's extension records the library it imports by its file name,
  # which is ferro-tao's.
  def test_the_extension_imports_the_library_ferro_tao_carries
    extension = File.join(DependentExtension.folder, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), TaoSuite.dylib
  end

  # Ruby for every value of the gem's that Ruby code can make, by the name of
  # its enum or class.
  VALUES = <<~RUBY
    dpi = Ferro::Tao::Dpi
    raw = RawKeyEvent.new(KeyCode::KeyA, ElementState::Released)
    units = -> (enum) { enum.constants.map { |name| enum.const_get(name) }.grep(enum) }
    values = {
      "ControlFlow" => [ControlFlow::Poll, ControlFlow::Wait, ControlFlow::Exit, ControlFlow::ExitWithCode.new(-(2 ** 31))],
      "DeviceEvent" => [*units.(DeviceEvent), DeviceEvent::Key.new(raw)],
      "DeviceId" => [DeviceId.dummy],
      "ElementState" => units.(ElementState),
      "Event" => [*units.(Event), Event::NewEvents.new(StartCause::Init), Event::UserEvent.new(nil)],
      "KeyCode" => [*units.(KeyCode), KeyCode::Unidentified.new(NativeKeyCode::Gtk.new(248))],
      "ModifiersState" => [ModifiersState.empty, ModifiersState::SHIFT | ModifiersState::ALT, ModifiersState.from_bits_retain(0xFFFF_FFFF)],
      "MouseButton" => [*units.(MouseButton), MouseButton::Other.new(65_535)],
      "MouseScrollDelta" => [MouseScrollDelta::LineDelta.new(0.1, -1.0), MouseScrollDelta::PixelDelta.new(dpi::PhysicalPosition.new(0.1, 1e300))],
      "NativeKeyCode" => [
        NativeKeyCode::Unidentified, NativeKeyCode::Windows.new(1), NativeKeyCode::MacOS.new(2),
        NativeKeyCode::Gtk.new(65_535), NativeKeyCode::Android.new(-(2 ** 31)),
      ],
      "RawKeyEvent" => [raw],
      "StartCause" => units.(StartCause),
      "TouchPhase" => units.(TouchPhase),
    }
  RUBY

  # tao's PartialEq is each value's ==, and its Debug text holds every field.
  def test_every_value_crosses_with_its_fields_and_comes_back
    seen, counts = with_dependent(VALUES + <<~RUBY)
      seen = values.to_h do |name, each|
        [name, each.map do |value|
          text, back = D.pass(name, value)
          [text == value.debug, back == value, back.class == value.class, back.frozen?]
        end.uniq]
      end
      [seen, values.transform_values(&:size)]
    RUBY

    assert_equal 13, seen.size
    seen.each { |name, each| assert_equal [[true] * 4], each, name }
    assert_equal({ "KeyCode" => 195, "Event" => 5, "TouchPhase" => 4 }, counts.slice("KeyCode", "Event", "TouchPhase"))
  end

  # A constant is the variant's one object, so Ruby code may compare a value
  # that another gem made with equal?.
  def test_a_variant_without_fields_comes_back_as_its_constant
    others = with_dependent(VALUES + <<~RUBY)
      values.slice("DeviceEvent", "ElementState", "Event", "KeyCode", "MouseButton", "NativeKeyCode", "StartCause", "TouchPhase")
        .flat_map { |name, each| each.reject { |value| value.respond_to?(:to_a) || D.pass(name, value).last.equal?(value) } }
        .map(&:debug)
    RUBY

    assert_empty others
  end

  # A time crosses as its distance from now, which each side reads for itself.
  def test_a_deadline_crosses_to_within_the_time_between_two_clock_readings
    text, apart = with_dependent(<<~RUBY)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 60
      text, back = D.pass("ControlFlow", ControlFlow::WaitUntil.new(deadline))
      [text, back.to_a.first - deadline]
    RUBY

    assert_match(/\AWaitUntil\(Instant/, text)
    assert_in_delta 0, apart, 0.05
  end

  def test_an_object_of_another_class_is_refused_as_a_wrong_argument
    names = %w[ControlFlow DeviceEvent DeviceId ElementState Event KeyCode ModifiersState MouseButton MouseScrollDelta NativeKeyCode RawKeyEvent StartCause TouchPhase]
    messages, event_loop, target = with_dependent(<<~RUBY)
      refusal = -> (&call) { call.call rescue [$!.class.name, $!.message] }
      [
        #{names.inspect}.map { |name| refusal.call { D.pass(name, Object.new) } },
        refusal.call { D.event_loop_debug(Object.new) },
        refusal.call { D.target_debug(Object.new) },
      ]
    RUBY

    assert_equal names.map { |name| ["TypeError", "wrong argument type Object (expected Ferro::Tao::#{name})"] }, messages
    assert_equal ["TypeError", "wrong argument type Object (expected Ferro::Tao::EventLoop)"], event_loop
    assert_equal ["TypeError", "wrong argument type Object (expected Ferro::Tao::EventLoopWindowTarget)"], target
  end

  # An instance of a subclass stands for the crate's value its class does.
  def test_an_instance_of_a_subclass_crosses_as_its_class_does
    texts = with_dependent(<<~RUBY)
      [
        D.pass("ControlFlow", Class.new(ControlFlow::ExitWithCode).new(3)).first,
        D.pass("MouseButton", Class.new(MouseButton::Other).new(4)).first,
        D.pass("RawKeyEvent", Class.new(RawKeyEvent).new(KeyCode::KeyA, ElementState::Pressed)).first,
      ]
    RUBY

    assert_equal ["ExitWithCode(3)", "Other(4)", "RawKeyEvent { physical_key: KeyA, state: Pressed }"], texts
  end
end
