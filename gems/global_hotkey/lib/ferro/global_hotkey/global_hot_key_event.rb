# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
    # SPDX-SnippetComment: GlobalHotKeyEvent, receiver, set_event_handler,
    #   and their docs from global-hotkey 0.11.0 src/lib.rs:36-45, 73-133
    #++

    class GlobalHotKeyEvent < Data.define(:id, :state)
      include Comparable
      include HashByIdentity

      def with(**changes)
        # The crate's struct has two public fields, so a Rust literal of other
        # types would not compile: each field is checked as the literal path
        # of HotKey.new checks its own.
        changed = super
        changed.__send__(:check_fields) unless changed.equal?(self)
        changed
      end

      def <=>(other)
        [id, state] <=> [other.id, other.state] if other.is_a?(GlobalHotKeyEvent)
      end

      def max(other)
        Ordering.greater?(self, other, GlobalHotKeyEvent) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, GlobalHotKeyEvent) ? other : self
      end

      def debug
        Native.event_debug(id, state.debug.to_sym)
      end

      private def check_fields
        GlobalHotkey.__send__(:u32, id)
        given = state
        return if given.is_a?(HotKeyState)

        named = [nil, true, false].include?(given) ? given.inspect : given.class
        raise TypeError, "wrong argument type #{named} (expected #{HotKeyState})"
      end

      class << self
        def new(...)
          # @type var event: GlobalHotKeyEvent
          event = super
          event.__send__(:check_fields)
          event
        end

        def id(event)
          check_event(event).id
        end

        def state(event)
          check_event(event).state
        end

        def receiver
          GlobalHotKeyEventReceiver.__send__(:new)
        end

        def set_event_handler(handler = nil, &block)
          # The crate keeps one handler for the process, so the choice lives
          # on this class alone, whichever subclass the call comes through.
          return GlobalHotKeyEvent.set_event_handler(handler, &block) unless equal?(GlobalHotKeyEvent)

          raise ArgumentError, "give a handler or a block, not both" if handler && block

          handler ||= block
          raise TypeError, "wrong argument type #{handler.class} (expected a callable)" unless handler.nil? || handler.respond_to?(:call)

          # Only the main Ractor may write this, so another is refused before
          # it fixes global-hotkey's choice of handler.
          @handler_thread ||= nil
          # global-hotkey keeps the process's first choice, which another
          # gem's extension may have made, so a thread starts only for a
          # handler it kept.
          kept = Native.set_event_handler(!handler.nil?)
          @handler_thread = start_handler(handler) if handler && kept
          nil
        end

        private def check_event(event)
          raise TypeError, "wrong argument type #{event.class} (expected #{GlobalHotKeyEvent})" unless event.is_a?(GlobalHotKeyEvent)

          event
        end

        private def start_handler(handler)
          Thread.new do
            Thread.current.name = "ferro-global_hotkey handler"
            # Kernel#loop would rescue a StopIteration the handler raises
            # and end the thread silently, with nothing reported.
            while true
              handler.call(GlobalHotkey.__send__(:event, GlobalHotkey.__send__(:settle, Native.handler_recv)))
            end
          ensure
            Native.handler_close
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
