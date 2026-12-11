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
        return value if value.is_a?(Quirks::EcmaRegexp)
        return text(value) if value.nil? || String.try_convert(value)
        # Answering the trait's methods is all Ruby can check of a type.
        return _ = value if value.respond_to?(:matches) && value.respond_to?(:pattern_string)

        raise TypeError, "wrong argument type #{value.class} (expected a regular expression)"
      end

      def self.regexp_class(value)
        # A Ruby String stands for a regex::Regex, the crate's default.
        return _ = value if value.equal?(String) || value.equal?(Quirks::EcmaRegexp)
        return _ = value if value.respond_to?(:syntax) && value.respond_to?(:parse)

        raise TypeError, "wrong argument #{value.inspect} (expected String, #{Quirks::EcmaRegexp}, or a class that answers syntax and parse)"
      end

      def self.regexps_of(component)
        inner = component.matcher.inner
        [component.to_h.fetch(:regexp), *inner_regexps(inner)]
      end

      def self.inner_regexps(inner)
        inner.is_a?(InnerMatcher::RegExp) ? [inner.to_h.fetch(:regexp)] : []
      end

      def self.regexp_kind(regexps)
        # A Rust struct literal infers R from its fields, so the regular
        # expressions it holds give it; one of another type raises TypeError
        # in the native layer, as Rust refuses it when it compiles.
        classes = regexps.compact.map(&:class).uniq
        if classes.empty? || classes == [String] then "Regex"
        elsif classes.all? { |klass| klass <= Quirks::EcmaRegexp } then "EcmaRegexp"
        elsif classes.one? && !classes.include?(String) then "Caller"
        else raise TypeError, "regular expressions of more than one type: #{classes.join(', ')}"
        end
      end

      def self.parse_input(init, options)
        raise TypeError, "wrong argument type #{init.class} (expected #{UrlPatternInit})" unless init.is_a?(UrlPatternInit)
        raise TypeError, "wrong argument type #{options.class} (expected #{UrlPatternOptions})" unless options.is_a?(UrlPatternOptions)

        [init.__send__(:to_native), (_ = options.regex_syntax).__send__(:to_native), options.ignore_case]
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

      def self.closure(name, callable, block)
        raise ArgumentError, "give #{name} or a block, not both" if callable && block

        closure = callable || block
        raise ArgumentError, "give #{name} or a block" if closure.nil?
        raise TypeError, "#{name} must respond to call" unless closure.respond_to?(:call)

        closure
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
