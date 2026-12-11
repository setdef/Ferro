# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0 OR MIT
#++

require "ferro/global_hotkey/internal/tuple_variant"

module Ferro
  module GlobalHotkey
    module Hotkey
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: Apache-2.0 OR MIT
      # SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
      # SPDX-SnippetComment: HotKeyParseError and its Display text from
      #   global-hotkey 0.11.0 src/hotkey.rs:38-46
      #++

      class HotKeyParseError < StandardError
        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        private def std_answers
          Native.error_std(GlobalHotkey.__send__(:variant_path, self), nil)
        end

        class UnsupportedKey < HotKeyParseError
          include TupleVariant
        end

        class EmptyToken < HotKeyParseError
          include TupleVariant
        end

        class InvalidFormat < HotKeyParseError
          include TupleVariant
        end
      end

      #--
      # SPDX-SnippetEnd
      #++

      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2017 Pyfisch
      # SPDX-SnippetComment: UnrecognizedCodeError and its Display text from
      #   keyboard-types 0.8.3 src/code.rs:940-954
      #++

      class UnrecognizedCodeError < StandardError
        def description
          warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
          std_answers.first
        end

        def source
          std_answers[1]
        end

        private def std_answers
          Native.error_std(GlobalHotkey.__send__(:variant_path, self), nil)
        end

        def initialize(message = nil)
          super(message || "Unrecognized code")
        end

        def debug
          Native.error_debug(GlobalHotkey.__send__(:variant_path, self), nil)
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
