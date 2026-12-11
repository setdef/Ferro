# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module Arguments # :nodoc:
      URL_CLASS = "Ferro::Url::Url"

      def self.text(value)
        return if value.nil?

        text = String.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into String" unless text

        -text.encode(Encoding::UTF_8)
      end

      def self.text!(value)
        text(value) || raise(TypeError, "no implicit conversion of nil into String")
      end

      def self.regexp(value)
        value.is_a?(Quirks::EcmaRegexp) ? value : text(value)
      end

      def self.regexp_class(value)
        # A Ruby String stands for a regex::Regex, the crate's default.
        if value.equal?(String) then "Regex"
        elsif value.equal?(Quirks::EcmaRegexp) then "EcmaRegexp"
        else raise TypeError, "wrong argument #{value.inspect} (expected String or #{Quirks::EcmaRegexp})"
        end
      end

      def self.url(value)
        return if value.nil?

        # Another gem's native layer owns a Url, so it is recognized by its
        # class's name and crosses as its text
        # (docs/contributors/design/translation.md).
        unless value.class.ancestors.any? { |ancestor| ancestor.name == URL_CLASS }
          raise TypeError, "wrong argument type #{value.class} (expected #{URL_CLASS})"
        end

        # A check by name does not narrow the type for Steep.
        (_ = value).dup.freeze
      end

      def self.boolean(value)
        case value
        when true, false then value
        else raise TypeError, "wrong argument type #{value.class} (expected true or false)"
        end
      end

      def self.char(value)
        return if value.nil?

        text = text!(value)
        raise ArgumentError, "expected a one-character String" unless text.each_char.count == 1

        text
      end
    end

    private_constant :Arguments
  end
end
