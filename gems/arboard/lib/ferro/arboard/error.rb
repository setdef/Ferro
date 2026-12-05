# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: Error variants, their docs, and their Display text
    #   from arboard 3.7.0 src/common.rs:14-65
    #++

    class Error < StandardError
      VARIANTS = %i[ContentNotAvailable ClipboardNotSupported ClipboardOccupied ConversionFailure Unknown].freeze
      private_constant :VARIANTS

      def self.description(error)
        raise TypeError, "wrong argument type #{error.class} (expected Ferro::Arboard::Error)" unless error.is_a?(Error)

        warn("Ferro::Arboard::Error.description is deprecated: use the Display impl or to_string()", uplevel: 1,
          category: :deprecated)
        error.__send__(:std_answers).first
      end

      def source
        std_answers[1]
      end

      private def std_answers
        Native.error_std(variant, nil)
      end

      private def variant
        self.class.ancestors.filter_map { |klass| klass.name.to_s.split("::").last&.to_sym }.find { |name| VARIANTS.include?(name) }
      end

      class ContentNotAvailable < Error
        def initialize(message = nil)
          super(message || "The clipboard contents were not available in the requested format or the clipboard " \
            "is empty.")
        end

        def debug
          Native.error_debug(:ContentNotAvailable, nil)
        end
      end

      class ClipboardNotSupported < Error
        def initialize(message = nil)
          super(message || "The selected clipboard is not supported with the current system configuration.")
        end

        def debug
          Native.error_debug(:ClipboardNotSupported, nil)
        end
      end

      class ClipboardOccupied < Error
        def initialize(message = nil)
          super(message || "The native clipboard is not accessible due to being held by another party.")
        end

        def debug
          Native.error_debug(:ClipboardOccupied, nil)
        end
      end

      class ConversionFailure < Error
        def initialize(message = nil)
          super(message || "The image or the text that was about the be transferred to/from the clipboard could " \
            "not be converted to the appropriate format.")
        end

        def debug
          Native.error_debug(:ConversionFailure, nil)
        end
      end

      class Unknown < Error
        attr_reader :description

        def initialize(description)
          @description = implicit_string(description)
          super("Unknown error while interacting with the clipboard: #{@description}")
        end

        def deconstruct_keys(_keys)
          { description: }
        end

        def debug
          Native.error_debug(:Unknown, description)
        end

        private def std_answers
          Native.error_std(:Unknown, description)
        end

        private def implicit_string(value)
          String.try_convert(value) or begin
            given = [nil, true, false].include?(value) ? value.inspect : value.class
            raise TypeError, "no implicit conversion of #{given} into String"
          end
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
