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
      # SPDX-SnippetComment: ParseIntoOwned and its docs from form_urlencoded
      #   1.2.3 src/lib.rs:101-115
      #++

      class ParseIntoOwned < Enumerator
        private_class_method :new

        def initialize(native, peeked) # :nodoc:
          @native = native
          @peeked = peeked
          # A lambda rather than a block: Steep fails on a block given to
          # super, as ferro-global_hotkey's IterNames says.
          super(&-> (pairs) { walk(pairs) })
        end

        private def walk(pairs)
          Parse.__send__(:walk_from, @native, @peeked, pairs)
        end

        private def initialize_copy(_source)
          raise TypeError, "can't copy #{self.class}: form_urlencoded's ParseIntoOwned is not Clone"
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
