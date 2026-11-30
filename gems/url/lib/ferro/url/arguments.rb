# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ipaddr"
require "socket"

module Ferro
  module Url
    module Arguments # :nodoc:
      def self.url(native)
        url = Url.allocate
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
        case host
        when Host::Domain then ["Domain", host.domain]
        when Host::Ipv4 then ["Ipv4", address(host.address, :ipv4?)]
        when Host::Ipv6 then ["Ipv6", address(host.address, :ipv6?)]
        else raise TypeError, "wrong argument type #{host.class} (expected #{Host})"
        end
      end

      def self.address(address, family)
        expected = "expected an #{(family == :ipv4?) ? 'IPv4' : 'IPv6'} IPAddr"
        raise TypeError, "wrong argument type #{address.class} (#{expected})" unless address.is_a?(IPAddr)
        raise TypeError, "wrong address family (#{expected})" unless address.public_send(family)

        address.to_i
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
        when Origin::Opaque
          raise TypeError, "wrong argument type #{origin.value.class} (expected #{OpaqueOrigin})" unless origin.value.is_a?(OpaqueOrigin)

          ["Opaque", origin.value.__send__(:native)]
        when Origin::Tuple then ["Tuple", origin.scheme, host_parts(origin.host), origin.port]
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

      def self.pairs(pairs, parameter)
        enumerated(pairs, parameter).map do |pair|
          name, value = pair
          [name, value]
        end
      end
    end
  end
end
