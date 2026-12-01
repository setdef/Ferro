# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    module FormatDescription
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: Jacob Pratt et al.
      # SPDX-SnippetComment: BorrowedFormatItem, OwnedFormatItem, their variants,
      #   conversions, and docs from time 0.3.55
      #   src/format_description/borrowed_format_item.rs and
      #   src/format_description/owned_format_item.rs
      #++

      module Item # :nodoc:
        include TupleVariant

        private def check(field)
          Arguments.item_field(_ = self, _ = field)
        end

        def debug
          Native.format_item_debug(0, Arguments.encode_item(_ = self))
        end
      end
      private_constant :Item

      module BorrowedFormatItem
        include Item

        def self.from(value)
          case value
          when FormatDescription::Component then Component.new(value)
          when Array then Compound.new(value)
          else raise TypeError, "no implicit conversion of #{value.class} into #{name}"
          end
        end

        def deconstruct
          [@field]
        end

        def to_a
          deconstruct
        end

        def ==(other)
          other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
        end

        class Literal
          include BorrowedFormatItem

          def ==(other)
            super || (other.is_a?(BorrowedFormatItem::StringLiteral) && deconstruct.first == (_ = other).deconstruct.first.b)
          end
        end

        class StringLiteral
          include BorrowedFormatItem

          def ==(other)
            super || (other.is_a?(LITERALS.fetch(:Literal)) && (_ = deconstruct.first).b == other.deconstruct.first)
          end
        end

        class Component
          include BorrowedFormatItem

          def ==(other)
            other.is_a?(FormatDescription::Component) ? deconstruct.first == other : super
          end
        end

        class Compound
          include BorrowedFormatItem

          def ==(other)
            other.is_a?(Array) ? deconstruct.first == other : super
          end
        end

        class Optional
          include BorrowedFormatItem
        end

        class First
          include BorrowedFormatItem
        end

        LITERALS = { Literal: Literal }.freeze
        private_constant :LITERALS

        deprecate_constant :Literal
      end

      module OwnedFormatItem
        include Item

        def self.from(value)
          case value
          when FormatDescription::Component then Component.new(value)
          when BorrowedFormatItem then Arguments.owned_item(value)
          when Array then Compound.new(Arguments.owned_items(value))
          else raise TypeError, "no implicit conversion of #{value.class} into #{name}"
          end
        end

        def deconstruct
          [@field]
        end

        def to_a
          deconstruct
        end

        def ==(other)
          other.instance_of?(self.class) && (_ = other).deconstruct == deconstruct
        end

        class Literal
          include OwnedFormatItem

          def ==(other)
            super || (other.is_a?(OwnedFormatItem::StringLiteral) && deconstruct.first == (_ = other).deconstruct.first.b)
          end
        end

        class StringLiteral
          include OwnedFormatItem

          def ==(other)
            super || (other.is_a?(LITERALS.fetch(:Literal)) && (_ = deconstruct.first).b == other.deconstruct.first)
          end
        end

        class Component
          include OwnedFormatItem

          def ==(other)
            other.is_a?(FormatDescription::Component) ? deconstruct.first == other : super
          end
        end

        class Compound
          include OwnedFormatItem

          def ==(other)
            other.is_a?(Array) ? deconstruct.first == other : super
          end
        end

        class Optional
          include OwnedFormatItem
        end

        class First
          include OwnedFormatItem
        end

        LITERALS = { Literal: Literal }.freeze
        private_constant :LITERALS

        deprecate_constant :Literal
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
