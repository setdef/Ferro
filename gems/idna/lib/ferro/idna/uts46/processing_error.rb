# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    module Uts46
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
      # SPDX-SnippetComment: ProcessingError, its variants, and their docs
      #   from idna 1.1.0 src/uts46.rs:421-433
      #++

      class ProcessingError < StandardError
        def ==(other)
          other.instance_of?(self.class)
        end

        class ValidityError < ProcessingError
          def initialize(message = nil)
            super(message || "ValidityError")
          end

          def debug
            Native.processing_error_debug(:ValidityError)
          end

          def to_i
            Native.variant_to_i(:ProcessingError, :ValidityError)
          end
        end

        class SinkError < ProcessingError
          def initialize(message = nil)
            super(message || "SinkError")
          end

          def debug
            Native.processing_error_debug(:SinkError)
          end

          def to_i
            Native.variant_to_i(:ProcessingError, :SinkError)
          end
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
