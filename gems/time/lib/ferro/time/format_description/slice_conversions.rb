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

      # time's conversions from format items to slices of them, as a
      # refinement of Ruby's Array, and SliceEquality, its comparisons.
      #
      # time implements <tt>TryFrom<BorrowedFormatItem></tt> for a slice of
      # items, <tt>TryFrom<OwnedFormatItem></tt> for a +Vec+ of them, and
      # +PartialEq+ between a slice and an item. Ruby's Array stands for a
      # slice and a +Vec+ alike, and changing Array for every program that
      # loads the gem would reach code that never asked for it, so the
      # impls are refinements, brought into scope with +using+ (plan 027,
      # decisions 4 and 6): this module adds Array.try_from, and
      # SliceEquality widens Array#==.
      #
      # Under it, <tt>Array.try_from(item)</tt> answers a Compound's items:
      # a BorrowedFormatItem::Compound's own frozen Array, as Rust lends the
      # slice, or a new, unfrozen Array of an OwnedFormatItem::Compound's
      # items, as Rust moves them into a +Vec+ its caller owns. Any other
      # item raises Error::DifferentVariant, and anything else +TypeError+.
      #
      # Mirrors time's <tt>TryFrom<BorrowedFormatItem> for &[BorrowedFormatItem]</tt>
      # (<tt>src/format_description/borrowed_format_item.rs:106-116</tt>)
      # and <tt>TryFrom<OwnedFormatItem> for Vec<OwnedFormatItem></tt>
      # (<tt>src/format_description/owned_format_item.rs:152-162</tt>).
      #
      # === Example
      #
      #   using Ferro::Time::FormatDescription::SliceConversions
      #
      #   fd = Ferro::Time::FormatDescription
      #   literal = fd::BorrowedFormatItem::StringLiteral.new("")
      #   compound = fd::BorrowedFormatItem::Compound.new([literal])
      #   Array.try_from(compound) == [literal] # => true
      #   Array.try_from(literal) # raises Ferro::Time::Error::DifferentVariant
      module SliceConversions
        refine Array.singleton_class do
          # The items of the Compound +item+.
          #
          # [item] BorrowedFormatItem or OwnedFormatItem.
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

      # time's +PartialEq+ between a slice of format items and an item, as
      # a refinement of Ruby's Array#== (plan 027, decision 6).
      #
      # Under it, <tt>array == item</tt> is +true+ where +item+ is a
      # Compound of equal items, as time's <tt>PartialEq<Item></tt> for a
      # slice has it, and +false+ for any other item; Ruby's own Array#==
      # answers everything else. <tt>compound == array</tt> needs no
      # refinement.
      #
      # Mirrors time's <tt>PartialEq<BorrowedFormatItem> for &[BorrowedFormatItem]</tt>
      # (<tt>src/format_description/borrowed_format_item.rs:139-144</tt>)
      # and <tt>PartialEq<OwnedFormatItem> for &[OwnedFormatItem]</tt>
      # (<tt>src/format_description/owned_format_item.rs:185-190</tt>).
      #
      # === Example
      #
      #   using Ferro::Time::FormatDescription::SliceEquality
      #
      #   literal = Ferro::Time::FormatDescription::BorrowedFormatItem::StringLiteral.new("")
      #   [literal] == Ferro::Time::FormatDescription::BorrowedFormatItem::Compound.new([literal]) # => true
      module SliceEquality
        refine Array do
          # Whether +other+ is a Compound of items equal to these, given a
          # format item; Ruby's own Array#== otherwise.
          #
          # [other] Object.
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
