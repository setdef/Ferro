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

      class Parse < Enumerator
        private_class_method :new

        def initialize(native) # :nodoc:
          @native = native
          # A lambda rather than a block: Steep fails on a block given to
          # super, as ferro-global-hotkey's IterNames says.
          super(&-> (pairs) { walk(pairs) })
        end

        def into_owned
          Enumerator.new(&-> (pairs) { walk(pairs) })
        end

        private def walk(pairs)
          parse = Native.parse_copy(@native)
          while (pair = Native.parse_next(parse))
            pairs << pair
          end
        end

        private def marshal_dump
          @native
        end

        private def marshal_load(native)
          __send__(:initialize, native)
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
