# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: OpaqueOrigin and its docs from url 2.5.9
    #   src/origin.rs:115-117
    #++

    class OpaqueOrigin
      private_class_method :new

      def initialize(native) # :nodoc:
        @native = native.freeze
        freeze
      end

      def ==(other)
        other.is_a?(OpaqueOrigin) && Native.opaque_origin_eq(@native, other.__send__(:native))
      end

      alias eql? ==

      def hash
        [OpaqueOrigin, Native.opaque_origin_hash(@native)].hash
      end

      def debug
        Native.opaque_origin_debug(@native)
      end

      private attr_reader :native # :nodoc:

      private def initialize_copy(original)
        super
        freeze
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
