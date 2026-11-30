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
      # SPDX-SnippetComment: time 0.3.55's impls of TryFrom and PartialEq for
      #   slices and Vecs of format items, src/format_description/borrowed_format_item.rs:106-144
      #   and src/format_description/owned_format_item.rs:152-190
      #++

      module SliceConversions
        refine Array.singleton_class do
          def try_from(item)
            fd = Ferro::Time::FormatDescription
            case item
            when fd::BorrowedFormatItem::Compound then _ = item.deconstruct.first
            when fd::OwnedFormatItem::Compound then (_ = item.deconstruct.first).dup
            when fd::BorrowedFormatItem, fd::OwnedFormatItem then raise Ferro::Time::Error::DifferentVariant
            else raise TypeError, "no implicit conversion of #{item.class} into a format item"
            end
          end
        end
      end

      module SliceEquality
        refine Array do
          def ==(other)
            fd = Ferro::Time::FormatDescription
            case other
            when fd::BorrowedFormatItem, fd::OwnedFormatItem then other == self
            else super
            end
          end
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
