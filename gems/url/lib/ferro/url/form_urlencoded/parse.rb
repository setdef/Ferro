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
      # SPDX-SnippetComment: Parse and its docs from form_urlencoded 1.2.3
      #   src/lib.rs:31-115
      #++

      class Parse
        include Enumerable

        private_class_method :new

        def initialize(native) # :nodoc:
          @native = native
        end

        def next
          Native.parse_next(@native)
        end

        def each
          return enum_for(:each) unless block_given?

          while (pair = self.next)
            yield pair
          end
          self
        end

        def into_owned
          dup.each
        end

        private def initialize_copy(source)
          super
          @native = Native.parse_copy(source.__send__(:native))
        end

        private attr_reader :native # :nodoc:
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
