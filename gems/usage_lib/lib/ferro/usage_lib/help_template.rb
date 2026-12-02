# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: usage-lib 7.5.0's help_template, src/help_template.rs:1-305
    #++

    module HelpTemplate
      SECTIONS = Native.help_template_sections

      STYLES = Native.help_template_styles

      def self.is_set(template)
        Native.help_template_is_set(Arguments.string(template))
      end

      def self.check(template)
        message = Native.help_template_check(Arguments.string(template))
        raise message if message
      end

      def self.substitute(template, section = nil, &block)
        Native.help_template_substitute(Arguments.string(template), HelpTemplate.__send__(:callable, section, block))
      end

      def self.check_style(specification)
        message = Native.help_template_check_style(Arguments.string(specification))
        raise message if message
      end

      private_class_method def self.callable(section, block)
        raise ArgumentError, "give section or a block, not both" if section && block

        answer = _ = section || block
        raise ArgumentError, "give section or a block" if answer.nil?
        raise TypeError, "wrong argument type #{answer.class} (expected a callable)" unless answer.respond_to?(:call)

        answer
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
