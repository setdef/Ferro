# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    module Arguments # :nodoc:
      def self.bytes(domain)
        raise TypeError, "no implicit conversion of #{domain.class} into String" unless domain.is_a?(String)

        domain
      end

      def self.deny_list(list)
        unless list.is_a?(Uts46::AsciiDenyList)
          raise TypeError, "wrong argument type #{list.class} (expected #{Uts46::AsciiDenyList})"
        end

        list.__send__(:native)
      end

      def self.variant(value, enum)
        raise TypeError, "wrong argument type #{value.class} (expected #{enum})" unless value.is_a?(enum)

        value.__send__(:name)
      end

      def self.pair(native)
        text, ok = native
        [text, ok ? nil : Errors.new]
      end
    end
  end
end
