# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module FormUrlencoded
    module Arguments # :nodoc:
      def self.writable!(object)
        raise FrozenError.new("can't modify frozen #{object.class}: #{object.inspect}", receiver: object) if object.frozen?
      end

      def self.responds?(object, name, include_private = false)
        # A BasicObject has no respond_to? of its own, so it is asked as
        # Ruby asks it, through Kernel's.
        case object
        when Kernel then object.respond_to?(name, include_private)
        else Kernel.instance_method(:respond_to?).bind_call(object, name, include_private)
        end
      end

      def self.class_of(object)
        Kernel.instance_method(:class).bind_call(object)
      end

      def self.target(target)
        return _ = target if writes?(target) && responds?(target, :finish, true)
        return _ = target if responds?(target, :as_mut_string) && responds?(target, :finish)

        raise TypeError, "wrong argument type #{class_of(target)} (expected a String or an object that answers as_mut_string and finish)"
      end

      def self.writes?(target)
        responds?(_ = target, :form_urlencoded_serialize, true)
      end

      def self.target_string(target)
        case target
        when String then target
        else
          string = target.as_mut_string
          raise TypeError, "#{class_of(_ = target)}#as_mut_string must return a String, not #{class_of(string)}" unless String === string

          string
        end
      end

      def self.slice(string, start, length)
        # Where Ruby's lengths are 32 bits, byteslice of any part of a String
        # of 2**31 - 1 bytes, its longest, ends the process, since it shares
        # the whole String, so the native layer copies the slice
        # (Native.slice_bytes explains why). magnus's RString#to_bytes copies
        # the whole String first, so a call holds one more copy of the String
        # than the slice needs (2 GiB more for the longest). RString#as_slice
        # would avoid that copy, but it is unsafe. The extra copy lasts only
        # until the call returns. The call serves a String of any length, and
        # no branch hides on the systems whose lengths are wide.
        Native.slice_bytes(string, start, length).force_encoding(string.encoding)
      end

      def self.encoded(bytes)
        raise TypeError, "an encoding override must return a String, not #{class_of(bytes)}" unless String === bytes

        bytes
      end

      def self.enumerable(value, name)
        # The signature says Enumerable, which is what the check is for; the
        # check asks the object, so that a value that is not one is refused.
        raise TypeError, "wrong argument type #{class_of(value)} for #{name} (expected an Enumerable)" unless responds?(value, :each)

        value
      end

      def self.enumerated(value, name)
        Kernel.instance_method(:to_enum).bind_call(enumerable(value, name), :each).to_a
      end

      def self.as_ref_str(item)
        responds?(item, :form_urlencoded_as_ref_str, true) ? (_ = item).__send__(:form_urlencoded_as_ref_str) : (_ = item)
      end

      def self.as_ref_strs(value, name)
        enumerated(value, name).map { |item| as_ref_str(item) }
      end

      def self.pairs(pairs, parameter)
        enumerated(pairs, parameter).each_with_index.map do |item, index|
          pair = Array.try_convert(item)
          raise TypeError, "wrong element type #{class_of(item)} at #{index} (expected array)" unless pair
          raise ArgumentError, "wrong array length at #{index} (expected 2, was #{pair.size})" unless pair.size == 2

          name, value = pair
          [as_ref_str(name), as_ref_str(value)]
        end
      end
    end
  end
end
