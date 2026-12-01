# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Url
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: ParseOptions, its methods, and their docs from
    #   url 2.5.9 src/lib.rs:251-315 and :607-632
    #++

    class ParseOptions
      private_class_method :new

      def initialize(base_url, encoding_override, violation_fn) # :nodoc:
        @base_url = base_url
        @encoding_override = encoding_override
        @violation_fn = violation_fn
        freeze
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      def base_url(new)
        raise TypeError, "wrong argument type #{new.class} (expected #{Url})" unless new.nil? || new.is_a?(Url)

        base = new && (new.frozen? ? new : new.dup.freeze)
        self.class.__send__(:new, base, @encoding_override, @violation_fn)
      end

      def encoding_override(new)
        self.class.__send__(:new, @base_url, callable(new), @violation_fn)
      end

      def syntax_violation_callback(new)
        self.class.__send__(:new, @base_url, @encoding_override, callable(new))
      end

      def parse(input)
        base = @base_url
        Arguments.url(Native.url_options_parse(input, base && Arguments.native(base), encoder, reporter))
      end

      private def callable(new)
        raise TypeError, "#{new.class} does not respond to call" unless new.nil? || new.respond_to?(:call)

        new
      end

      private def encoder
        encoding = @encoding_override
        return unless encoding

        -> (text) { Arguments.encoded(encoding.method(:call).call(text)) }
      end

      private def reporter
        report = @violation_fn
        return unless report

        -> (name, description, to_i) { report.method(:call).call(SyntaxViolation.__send__(:reported, name, description, to_i)) }
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
