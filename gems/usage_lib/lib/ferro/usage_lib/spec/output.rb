# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

module Ferro
  module UsageLib
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: MIT
    # SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    # SPDX-SnippetComment: SpecOutput, Framing, Selector, and the effective outputs, usage-lib 7.6.0 src/spec/output.rs:79-666
    #++

    class SpecOutput
      include Model::Owned
      private_class_method :allocate

      def select_argv(cmd)
        Native.output_select_argv(self, cmd)
      end
    end

    class Framing
      extend Model::FieldlessEnum
      include Model::Variant
      include Model::Ordered

      variants :Text, :Json, :Jsonl

      def self.default
        _ = native_default
      end

      def self.from_str(text)
        _ = native_from_str(text)
      end

      def to_s
        native(:to_s)
      end

      def as_str
        native(:as_str)
      end

      def is_streaming
        native_bool(:is_streaming)
      end

      def max(other)
        Ordering.greater?(self, other, Framing) ? self : other
      end

      def min(other)
        Ordering.greater?(self, other, Framing) ? other : self
      end
    end

    module Selector
      include Model::HashByIdentity

      class Value < Data.define(:flag, :value)
        include Selector
      end

      class Present < Data.define(:flag)
        include Selector
      end

      def argv
        Native.selector_argv(native_parts)
      end

      def debug
        Native.selector_debug(native_parts)
      end

      private def native_parts
        (_ = self).deconstruct.map { |part| Arguments.string(part) }
      end
    end

    def self.effective_outputs(spec, path)
      Native.effective(:outputs, spec, Array(path))
    end

    def self.effective_select(spec, path)
      Native.effective(:select, spec, Array(path))
    end

    def self.effective_outputs_ref(spec, path)
      effective_outputs(spec, path)
    end

    def self.effective_select_ref(spec, path)
      effective_select(spec, path)
    end

    class Spec
      module Output
        SpecOutput = UsageLib::SpecOutput

        Framing = UsageLib::Framing

        Selector = UsageLib::Selector

        def self.has_outputs(spec, path)
          Native.effective(:has_outputs, spec, Array(path))
        end

        def self.effective_outputs(spec, path)
          UsageLib.effective_outputs(spec, path)
        end

        def self.effective_outputs_ref(spec, path)
          UsageLib.effective_outputs_ref(spec, path)
        end

        def self.effective_select(spec, path)
          UsageLib.effective_select(spec, path)
        end

        def self.effective_select_ref(spec, path)
          UsageLib.effective_select_ref(spec, path)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
