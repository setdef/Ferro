# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/notify_rust/ferro_notify_rust"

module Ferro
  module NotifyRust
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
    # SPDX-SnippetComment: Error, ErrorKind, and their Display text from
    #   notify-rust 4.19.0 src/error.rs:15-78
    #++

    class Error < StandardError
      def self.from(text)
        Msg.new(NotifyRust.__send__(:string, text))
      end

      def debug
        @debug
      end

      def description
        warn "use the Display impl or to_string()", category: :deprecated, uplevel: 1
        std_answers.first
      end

      def source
        std_answers[1]
      end

      private def std_answers
        Native.error_std
      end

      class Msg < Error
        def debug
          @debug || Native.error_debug(:Msg, message)
        end
      end

      class Parse < Error
      end

      class SpecVersion < Error
        def debug
          @debug || Native.error_debug(:SpecVersion, message)
        end
      end

      class Conversion < Error
        def initialize(conversion = "")
          @conversion = conversion.to_s
          super("Conversion Error: #{@conversion}")
        end

        def debug
          @debug || Native.error_debug(:Conversion, @conversion)
        end
      end

      class ImplementationMissing < Error
        def initialize(message = nil)
          super(message || 'No Dbus implementation available, please compile with either feature ="z" or feature="d"')
        end

        def debug
          @debug || Native.error_debug(:ImplementationMissing, nil)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
