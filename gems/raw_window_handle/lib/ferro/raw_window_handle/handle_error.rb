# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
#++

require "ferro/raw_window_handle/ferro_raw_window_handle"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
  # SPDX-SnippetCopyrightText: 2019 Osspial
  # SPDX-SnippetComment: HandleError and its Display text from
  #   raw-window-handle 0.6.2 src/lib.rs:346-391
  #++

  module RawWindowHandle
    class HandleError < StandardError
      def debug
        Native.handle_error_debug(self)
      end

      def description
        warn("#{self.class}#description is deprecated: use the Display impl or to_string()", uplevel: 1, category: :deprecated)
        Native.handle_error_description(self)
      end

      def source
        nil
      end

      class NotSupported < HandleError
        def initialize(message = nil)
          super(message || "the underlying handle cannot be represented using the types in this crate")
        end
      end

      class Unavailable < HandleError
        def initialize(message = nil)
          super(message || "the underlying handle is not available")
        end
      end
    end
  end

  #--
  # SPDX-SnippetEnd
  #++
end
