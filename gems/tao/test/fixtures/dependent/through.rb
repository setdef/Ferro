# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require_relative "ferro_tao_dependent"

# Has each of ferro-tao's methods that reaches tao run the extension's
# function in its place while it is on, so that a test of a method's
# contract tests what another gem's users get
# (test/through_another_gem.rb).
module FerroTaoDependent
  class << self
    attr_accessor :on

    # tao's Debug text of +value+, whose enum or class in Ferro::Tao is
    # +name+, by way of tao's value.
    def debug(name, value)
      pass(name, value).first
    end
  end

  # Gives +klass+ the methods that +calls+ lists, each with the call that runs
  # in its place while FerroTaoDependent is on, which takes the receiver and
  # the method's block, and answers :super for a case that it leaves alone.
  def self.route(klass, calls)
    klass.prepend(Module.new do
      calls.each do |name, call|
        define_method(name) do |&block|
          answer = FerroTaoDependent.on ? call.call(self, block) : :super
          (answer == :super) ? super(&block) : answer
        end
      end
    end)
  end

  route(Ferro::Tao::EventLoop.singleton_class, new: -> (_, _) { event_loop_new })
  route(Ferro::Tao::EventLoop,
    debug: -> (event_loop, _) { event_loop_debug(event_loop) },
    run_return: -> (event_loop, block) { block ? run_return(event_loop, block) : :super },
    run: -> (event_loop, block) { block ? run(event_loop, block) : :super })
  route(Ferro::Tao::EventLoopWindowTarget, debug: -> (target, _) { target_debug(target) })

  # Whether tao's value of +value+ is lost, as it is for one that a test made of
  # parts, and for the copy that Marshal makes, which it doesn't freeze.
  def self.lost?(value)
    value.respond_to?(:kept, true) && !(value.frozen? && value.__send__(:kept))
  end

  debug = -> (name) { -> (value, _) { lost?(value) ? :super : debug(name, value) } }
  %w[ControlFlow DeviceEvent ElementState Event KeyCode MouseButton MouseScrollDelta NativeKeyCode StartCause TouchPhase].each do |name|
    enum = Ferro::Tao.const_get(name)
    variants = enum.constants.map { |constant| enum.const_get(constant) }
    variants.map { |variant| variant.is_a?(Class) ? variant : variant.class }.uniq.each do |variant|
      route(variant, debug: debug.call(name))
    end
  end
  %w[DeviceId ModifiersState RawKeyEvent].each { |name| route(Ferro::Tao.const_get(name), debug: debug.call(name)) }
end
