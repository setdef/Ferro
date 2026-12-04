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
    # SPDX-SnippetComment: FormatConfigBuilder, its methods, and their docs
    #   from kdl 6.7.1 src/fmt.rs:37-112
    #++

    class FormatConfigBuilder
      include NotClone

      def initialize # :nodoc:
        @native = Native.format_config_builder_new
      end

      def self.default
        wrap(Native.format_config_builder_default)
      end

      def self.wrap(native) # :nodoc:
        allocate.tap { |instance| instance.instance_variable_set(:@native, native) }
      end
      private_class_method :wrap, :allocate

      def maybe_indent_level(indent_level)
        step { Native.format_config_builder_maybe_indent_level(native, indent_level.nil? ? nil : Arguments.typed(::Integer, indent_level)) }
      end

      def indent_level(indent_level)
        step { Native.format_config_builder_indent_level(native, Arguments.typed(::Integer, indent_level)) }
      end

      def maybe_indent(indent)
        step { Native.format_config_builder_maybe_indent(native, indent) }
      end

      def indent(indent)
        step { Native.format_config_builder_indent(native, indent) }
      end

      def maybe_no_comments(no_comments)
        step { Native.format_config_builder_maybe_no_comments(native, no_comments.nil? ? nil : Arguments.boolean(no_comments)) }
      end

      def no_comments(no_comments)
        step { Native.format_config_builder_no_comments(native, Arguments.boolean(no_comments)) }
      end

      def build
        live!
        config = Native.format_config_builder_build(native)
        @consumed_by = "build" unless frozen?
        FormatConfig.__send__(:wrap, config)
      end

      def debug
        live!
        Native.format_config_builder_debug(native)
      end

      private attr_reader :native # :nodoc:

      private def step
        live!
        @native = yield
        self
      end

      private def live!
        raise IOError, "#{self.class} consumed by #{@consumed_by}" if @consumed_by
      end

      private def initialize_copy(_source)
        raise TypeError, "can't copy #{self.class}: kdl's FormatConfigBuilder is not Clone"
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
