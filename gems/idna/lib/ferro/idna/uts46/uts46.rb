# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Idna
    module Uts46
      #--
      # SPDX-SnippetBegin
      # SPDX-License-Identifier: MIT OR Apache-2.0
      # SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
      # SPDX-SnippetComment: Uts46, its methods, and their docs from idna
      #   1.1.0 src/uts46.rs:488-1045
      #++

      class Uts46
        def initialize
          freeze
        end

        def initialize_copy(_original) # :nodoc:
          raise TypeError, "allocator undefined for #{self.class}"
        end

        def self.default
          new
        end

        def to_ascii(domain_name, ascii_deny_list, hyphens, dns_length)
          Native.uts46_to_ascii(Arguments.bytes(domain_name), Arguments.deny_list(ascii_deny_list),
            Arguments.variant(hyphens, Hyphens), Arguments.variant(dns_length, DnsLength))
        end

        def to_unicode(domain_name, ascii_deny_list, hyphens)
          Arguments.pair(Native.uts46_to_unicode(Arguments.bytes(domain_name),
            Arguments.deny_list(ascii_deny_list), Arguments.variant(hyphens, Hyphens)))
        end

        def to_user_interface(domain_name, ascii_deny_list, hyphens, output_as_unicode = nil, &block)
          decide = callback(output_as_unicode, block)
          Arguments.pair(Native.uts46_to_user_interface(Arguments.bytes(domain_name),
            Arguments.deny_list(ascii_deny_list), Arguments.variant(hyphens, Hyphens), decide))
        end

        def process(domain_name, ascii_deny_list, hyphens, error_policy, output_as_unicode, sink, ascii_sink)
          check_sink(sink)
          check_sink(ascii_sink) unless ascii_sink.nil?
          outcome, written, ascii_written = Native.uts46_process(Arguments.bytes(domain_name),
            Arguments.deny_list(ascii_deny_list), Arguments.variant(hyphens, Hyphens),
            Arguments.variant(error_policy, ErrorPolicy), callback(output_as_unicode, nil), !ascii_sink.nil?)
          sink << written
          ascii_sink << ascii_written if ascii_sink && ascii_written
          settle(outcome)
        end

        private def callback(output_as_unicode, block)
          raise ArgumentError, "give output_as_unicode or a block, not both" if output_as_unicode && block

          decide = output_as_unicode || block
          raise ArgumentError, "give output_as_unicode or a block" if decide.nil?
          raise TypeError, "output_as_unicode must respond to call" unless decide.respond_to?(:call)

          decide
        end

        private def check_sink(sink)
          raise TypeError, "no implicit conversion of #{Arguments.named(sink)} into String" unless sink.is_a?(String)
          raise FrozenError.new("can't modify frozen String: #{sink.inspect}", receiver: sink) if sink.frozen?
        end

        private def settle(outcome)
          kind, variant = outcome.split("::")
          case kind
          when "ProcessingSuccess" then ProcessingSuccess.const_get(variant.to_s, false)
          else raise ProcessingError.const_get(variant.to_s, false)
          end
        end
      end

      #--
      # SPDX-SnippetEnd
      #++
    end
  end
end
