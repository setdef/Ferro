# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

require "ferro/usage_lib/ferro_usage_lib"

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: Spec and its readers, from usage-lib 7.5.0
    #   src/spec/mod.rs:49-1722
    #++

    class Spec
      include Model::Owned
      private_class_method :new, :allocate

      def completer(cmd, arg)
        Native.spec_completer(self, cmd, arg)
      end

      def for_view(id)
        Arguments.settle(Native.spec_for_view(self, Arguments.string(id)))
      end

      def view_for_program(program)
        Native.spec_view_for_program(self, Arguments.string(program))
      end

      def resolve_mount_outputs(outputs)
        Arguments.settle(Native.spec_resolve_mount_outputs(self, Arguments.env(outputs)))
      end

      def self.from(cmd)
        Native.spec_from_command(cmd)
      end

      def self.parse_spec(text)
        warn("Ferro::UsageLib::Spec.parse_spec is deprecated, as usage's Spec::parse_spec is", category: :deprecated, uplevel: 1)
        Arguments.settle(Native.spec_parse_spec(Arguments.string(text)))
      end

      def self.from_str(text)
        Arguments.settle(Native.spec_from_str(Arguments.string(text)))
      end

      def self.parse_file(path)
        Arguments.settle(Native.spec_parse_file(Arguments.path(path)))
      end

      def self.parse_script(path)
        Arguments.settle(Native.spec_parse_script(Arguments.path(path)))
      end

      def self.parse_script_str(text)
        Arguments.settle(Native.spec_parse_script_str(Arguments.string(text)))
      end

      def self.parse_str_with_path(text, path)
        Arguments.settle(Native.spec_parse_str_with_path(Arguments.string(text), Arguments.path(path)))
      end

      def self.parse_str_with_path_and_env(text, path, env)
        Arguments.settle(
          Native.spec_parse_str_with_path_and_env(Arguments.string(text), Arguments.path(path), Arguments.env(env)),
        )
      end

      def self.is_true(value)
        Native.spec_is_true(value)
      end

      def self.is_false(value)
        Native.spec_is_false(value)
      end

      def to_s
        Native.spec_to_s(self)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
