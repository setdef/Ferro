# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    module FormUrlencoded
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
      # SPDX-SnippetComment: ByteSerialize and its docs from form_urlencoded
      #   1.2.3 src/lib.rs:117-172
      #++

      class ByteSerialize
        include Enumerable

        private_class_method :new

        def initialize(native) # :nodoc:
          @native = native
        end

        def next
          Native.byte_serialize_next(@native)
        end

        def each
          return enum_for(:each) unless block_given?

          while (slice = self.next)
            yield slice
          end
          self
        end

        def size_hint
          Native.byte_serialize_size_hint(@native)
        end

        def debug
          Native.byte_serialize_debug(@native)
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: form_urlencoded's ByteSerialize is not Clone"
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
