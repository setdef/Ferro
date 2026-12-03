# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: NodeKey, its variants, and their conversions from
    #   kdl 6.7.1 src/node.rs:754-779
    #++

    module NodeKey
      include HashByIdentity

      def self.from(value)
        case value
        when NodeKey then value
        when ::String then Key.new(KdlIdentifier.from(value))
        when ::Integer then Index.new(value)
        else raise TypeError, "no implicit conversion of #{Arguments.shown(value)} into Ferro::Kdl::NodeKey"
        end
      end

      def debug
        Native.node_key_debug(parts)
      end

      def ==(other)
        return false unless other.instance_of?(self.class)

        (_ = other).to_a == (_ = self).to_a
      end

      private def parts
        __send__(:native_parts)
      end

      class Key
        include TupleVariant
        include NodeKey

        def initialize(identifier)
          hold(Arguments.typed(KdlIdentifier, identifier).dup.freeze)
        end

        private def native_parts
          [0, (_ = @fields).first.__send__(:native)]
        end
      end

      class Index
        include TupleVariant
        include NodeKey

        def initialize(index)
          hold(Native.usize(Arguments.typed(::Integer, index)))
        end

        private def native_parts
          [1, (_ = @fields).first]
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
