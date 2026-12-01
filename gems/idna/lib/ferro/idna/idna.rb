# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT OR Apache-2.0
    # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    # SPDX-SnippetComment: Idna, its methods, and their docs from idna 1.1.0
    #   src/deprecated.rs:64-129
    #++

    class Idna
      def initialize(config)
        raise TypeError, "wrong argument type #{Arguments.named(config)} (expected Ferro::Idna::Config)" unless config.is_a?(ConfigType)

        @config = config
        freeze
      end

      def initialize_copy(_original) # :nodoc:
        raise TypeError, "allocator undefined for #{self.class}"
      end

      def self.default
        new(ConfigType.default)
      end

      def to_ascii(domain, out)
        run(:idna_to_ascii, domain, out)
      end

      def to_unicode(domain, out)
        run(:idna_to_unicode, domain, out)
      end

      private def run(function, domain, out)
        raise TypeError, "no implicit conversion of #{Arguments.named(out)} into String" unless out.is_a?(String)
        raise FrozenError.new("can't modify frozen String: #{out.inspect}", receiver: out) if out.frozen?

        appended, ok = Native.public_send(function, @config.__send__(:flags), domain, out)
        Arguments.append(out, appended)
        raise Errors unless ok

        nil
      end
    end

    #--
    # SPDX-SnippetEnd
    #++

    deprecate_constant :Idna
  end
end
