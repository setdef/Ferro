# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ipaddr"
require "socket"

module Ferro
  module Url
    module Arguments # :nodoc:
      def self.url(native, receiver = Url)
        url = receiver.allocate
        url.__send__(:initialize_native, native)
        url
      end

      def self.native(url)
        raise TypeError, "wrong argument type #{url.class} (expected #{Url})" unless url.is_a?(Url)

        url.__send__(:native)
      end

      def self.host(parts)
        variant, value = parts
        case variant
        when "Domain" then Host::Domain.new(value.to_s)
        when "Ipv4" then Host::Ipv4.new(IPAddr.new_ntoh([Integer(value)].pack("N")))
        else Host::Ipv6.new(IPAddr.new_ntoh([Integer(value) >> 64, Integer(value) & 0xFFFF_FFFF_FFFF_FFFF].pack("Q>Q>")))
        end
      end

      def self.host_parts(host)
        field = (_ = host_value(_ = host)).deconstruct.first
        case host
        when Host::Domain then ["Domain", field]
        when Host::Ipv4 then ["Ipv4", field.to_i]
        else ["Ipv6", field.to_i]
        end
      end

      def self.host_value(host)
        return host if host.is_a?(Host::Domain) || host.is_a?(Host::Ipv4) || host.is_a?(Host::Ipv6)

        raise TypeError, "wrong argument type #{host.class} (expected #{Host})"
      end

      def self.ip_address(address, family)
        expected = "expected an #{(family == :ipv4?) ? 'IPv4' : 'IPv6'} IPAddr"
        raise TypeError, "wrong argument type #{address.class} (#{expected})" unless address.is_a?(IPAddr)
        raise TypeError, "wrong address family (#{expected})" unless address.public_send(family)

        Ractor.make_shareable(IPAddr.new_ntoh(address.hton))
      end

      def self.opaque_origin(opaque)
        return opaque if opaque.is_a?(OpaqueOrigin)

        raise TypeError, "wrong argument type #{opaque.class} (expected #{OpaqueOrigin})"
      end

      def self.origin(parts)
        case parts
        in ["Opaque", native]
          opaque = OpaqueOrigin.allocate
          opaque.__send__(:initialize, native)
          Origin::Opaque.new(opaque)
        in ["Tuple", scheme, host, port]
          Origin::Tuple.new(scheme, host(host), port)
        end
      end

      def self.origin_parts(origin)
        case origin
        when Origin::Opaque then ["Opaque", (_ = origin.deconstruct.first).__send__(:native)]
        when Origin::Tuple
          scheme, host, port = _ = origin.deconstruct
          ["Tuple", scheme, host_parts(host), port]
        else raise TypeError, "wrong argument type #{origin.class} (expected #{Origin})"
        end
      end

      def self.target(target)
        return _ = target if target.respond_to?(:as_mut_string) && target.respond_to?(:finish)

        raise TypeError, "wrong argument type #{target.class} (expected a String or an object that answers as_mut_string and finish)"
      end

      def self.target_string(target)
        case target
        when String then target
        else
          string = target.as_mut_string
          raise TypeError, "#{(_ = target).class}#as_mut_string must return a String, not #{string.class}" unless string.is_a?(String)

          string
        end
      end

      def self.copy(string)
        # Where Ruby's lengths are 32 bits, every copy Ruby makes of a whole
        # String of 2**31 - 1 bytes, its longest, by String#b, String.new on
        # Ruby 4.1, or dup of a subclass or of a String with instance
        # variables, ends the process, so the native layer copies it
        # (Native.binary_copy explains why).
        Native.binary_copy(string).force_encoding(string.encoding)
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
        raise TypeError, "an encoding override must return a String, not #{bytes.class}" unless bytes.is_a?(String)

        bytes
      end

      def self.path(path)
        case path
        when String then path
        else File.path(path)
        end
      end

      def self.enumerable(value, name)
        # The signature says Enumerable, which is what the check is for; the
        # check asks the object, so that a value that is not one is refused.
        raise TypeError, "wrong argument type #{value.class} for #{name} (expected an Enumerable)" unless value.respond_to?(:each) # steep:ignore NoMethod

        value
      end

      def self.enumerated(value, name)
        enumerable(value, name).to_enum(:each).to_a
      end

      def self.as_ref_str(item)
        item.is_a?(Url) ? item.as_str : item
      end

      def self.as_ref_strs(value, name)
        enumerated(value, name).map { |item| as_ref_str(item) }
      end

      def self.pairs(pairs, parameter)
        enumerated(pairs, parameter).each_with_index.map do |item, index|
          pair = Array.try_convert(item)
          raise TypeError, "wrong element type #{item.class} at #{index} (expected array)" unless pair
          raise ArgumentError, "wrong array length at #{index} (expected 2, was #{pair.size})" unless pair.size == 2

          name, value = pair
          [as_ref_str(name), as_ref_str(value)]
        end
      end
    end
  end
end
