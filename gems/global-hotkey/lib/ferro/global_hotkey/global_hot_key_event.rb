# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

module Ferro
  module GlobalHotkey
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
    # SPDX-SnippetComment: GlobalHotKeyEvent, receiver, set_event_handler,
    #   and their docs from global-hotkey 0.10.0 src/lib.rs:36-45, 73-133
    #++

    class GlobalHotKeyEvent < Data.define(:id, :state)
      include Comparable
      include HashByIdentity

      def <=>(other)
        [id, state] <=> [other.id, other.state] if other.is_a?(GlobalHotKeyEvent)
      end

      def debug
        given = state
        raise TypeError, "wrong argument type #{given.class} (expected #{HotKeyState})" unless given.is_a?(HotKeyState)

        Native.event_debug(id, given.debug.to_sym)
      end

      class << self
        def receiver
          GlobalHotKeyEventReceiver.__send__(:new)
        end

        def set_event_handler(handler = nil, &block)
          raise ArgumentError, "give a handler or a block, not both" if handler && block

          handler ||= block
          raise TypeError, "wrong argument type #{handler.class} (expected a callable)" unless handler.nil? || handler.respond_to?(:call)

          unless defined?(@handler_chosen)
            @handler_chosen = true
            @handler_thread = start_handler(handler) if handler
          end
          Native.set_event_handler(!handler.nil?)
          nil
        end

        private def start_handler(handler)
          Thread.new do
            Thread.current.name = "ferro-global-hotkey handler"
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
