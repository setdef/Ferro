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
      # SPDX-SnippetComment: AsciiDenyList, its constants, and their docs
      #   from idna 1.1.0 src/uts46.rs:269-352
      #++

      class AsciiDenyList
        class << self
          def new(deny_glyphless, deny_list)
            from_native(Native.ascii_deny_list_new(deny_glyphless, deny_list))
          end

          private def from_native(native)
            list = allocate
            list.__send__(:initialize, native)
            list
          end
        end

        def initialize(native)
          @native = native.freeze
          freeze
        end

        def ==(other)
          other.is_a?(AsciiDenyList) && Native.ascii_deny_list_eq(@native, other.__send__(:native))
        end

        def dup
          self
        end

        def clone(freeze: true)
          raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

          self
        end

        private attr_reader :native # :nodoc:

        EMPTY = from_native(Native.ascii_deny_list_constant(:EMPTY))

        STD3 = from_native(Native.ascii_deny_list_constant(:STD3))

        URL = from_native(Native.ascii_deny_list_constant(:URL))
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
