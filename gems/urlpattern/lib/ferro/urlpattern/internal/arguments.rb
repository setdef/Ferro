# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module Urlpattern
    module Arguments # :nodoc:
      URL_CLASS = "Ferro::Url::Url"

      # An Option<String>: nil, or a String, read as UTF-8 text.
      def self.text(value)
        return if value.nil?

        text = String.try_convert(value)
        raise TypeError, "no implicit conversion of #{value.class} into String" unless text

        -text.encode(Encoding::UTF_8)
      end

      # A String, never nil.
      def self.text!(value)
        text(value) || raise(TypeError, "no implicit conversion of nil into String")
      end

      # An Option<Url>: nil, or a Ferro::Url::Url. Another gem's native
      # layer owns a Url, so it is recognized by its class's name and
      # crosses as its text (docs/contributors/design/translation.md).
      def self.url(value)
        return if value.nil?
        unless value.class.ancestors.any? { |ancestor| ancestor.name == URL_CLASS }
          raise TypeError, "wrong argument type #{value.class} (expected #{URL_CLASS})"
        end

        value.dup.freeze
      end

      def self.boolean(value)
        return value if [true, false].include?(value)

        raise TypeError, "wrong argument type #{value.class} (expected true or false)"
      end

      # An Option<char>: nil, or a one-character String.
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
