# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

module Ferro
  module Kdl
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0
    # SPDX-SnippetCopyrightText: 2020 Kat Marchán
    # SPDX-SnippetComment: FormatConfig, its methods, and their docs from
    #   kdl 6.7.1 src/fmt.rs:3-35
    #++

    class FormatConfig
      include NotClone

      def self.default
        wrap(Native.format_config_default)
      end

      def self.builder
        FormatConfigBuilder.new
      end

      def self.wrap(native) # :nodoc:
        allocate.tap { |instance| instance.instance_variable_set(:@native, native) }
      end
      private_class_method :wrap, :new, :allocate

      def indent_level
        fields.fetch(0)
      end

      def indent_level=(indent_level)
        _, indent, no_comments, keep = fields
        replace(Arguments.typed(::Integer, indent_level), indent, no_comments, keep)
        indent_level
      end

      def indent
        fields.fetch(1)
      end

      def indent=(indent)
        level, _, no_comments, keep = fields
        replace(level, indent, no_comments, keep)
        indent
      end

      def no_comments
        fields.fetch(2)
      end

      def no_comments=(no_comments)
        level, indent, _, keep = fields
        replace(level, indent, Arguments.boolean(no_comments), keep)
        no_comments
      end

      def entry_autoformate_keep
        fields.fetch(3)
      end

      def entry_autoformate_keep=(keep)
        level, indent, no_comments, = fields
        replace(level, indent, no_comments, Arguments.boolean(keep))
        keep
      end

      def debug
        Native.format_config_debug(native)
      end

      private attr_reader :native # :nodoc:

      private def fields
        Native.format_config_fields(native)
      end

      private def replace(level, indent, no_comments, keep)
        @native = Native.format_config_new(level, indent, no_comments, keep)
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: kdl's FormatConfig is not Clone"
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
