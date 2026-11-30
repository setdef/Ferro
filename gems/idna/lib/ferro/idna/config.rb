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
    # SPDX-SnippetComment: Config, its methods, and their docs from idna
    #   1.1.0 src/deprecated.rs:131-248
    #++

    class Config
      private_class_method :new

      def self.default
        new(false, false, false, false)
      end

      def initialize(use_std3_ascii_rules, transitional_processing, verify_dns_length, check_hyphens) # :nodoc:
        @flags = [use_std3_ascii_rules, transitional_processing, verify_dns_length, check_hyphens].freeze
        freeze
      end

      def use_std3_ascii_rules(value)
        with(0, value)
      end

      def transitional_processing(value)
        with(1, value)
      end

      def verify_dns_length(value)
        with(2, value)
      end

      def check_hyphens(value)
        with(3, value)
      end

      def use_idna_2008_rules(value)
        Native.config_use_idna_2008_rules(value)
        self
      end

      def to_ascii(domain)
        Native.config_to_ascii(@flags, domain)
      end

      def to_unicode(domain)
        Arguments.pair(Native.config_to_unicode(@flags, domain))
      end

      def dup
        self
      end

      def clone(freeze: true)
        raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

        self
      end

      private attr_reader :flags # :nodoc:

      private def with(index, value)
        std3, transitional, dns_length, hyphens = @flags.each_with_index.map do |flag, place|
          (place == index) ? (value ? true : false) : flag
        end
        self.class.__send__(:new, std3, transitional, dns_length, hyphens)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++

    ConfigType = Config # :nodoc:
    private_constant :ConfigType
    deprecate_constant :Config
  end
end
