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
    # SPDX-SnippetComment: usage-lib 7.4.1's complete, src/complete/mod.rs:1-90
    #++

    module Complete
      class CompleteOptions < Data.define(:usage_bin, :shell, :bin, :cache_key, :spec, :usage_cmd, :source_file)
        include Model::ByIdentity

        def initialize(**members)
          # @type method initialize: (**(String | Spec | nil)) -> void
          spec = members[:spec]
          Data.instance_method(:initialize).bind_call(self, **members, spec: spec&.dup&.freeze)
        end
      end

      def self.complete(options)
        raise TypeError, "wrong argument type #{options.class} (expected #{CompleteOptions})" unless
          options.is_a?(CompleteOptions)

        members = [
          Arguments.string(options.usage_bin),
          Arguments.string(options.shell),
          Arguments.string(options.bin),
          options.cache_key && Arguments.string(options.cache_key),
          options.spec,
          options.usage_cmd && Arguments.string(options.usage_cmd),
          options.source_file && Arguments.string(options.source_file),
        ]
        Arguments.settle(Native.complete(_ = members))
      end

      def self.complete_init(shell, usage_bin)
        Arguments.settle(Native.complete_init(Arguments.string(shell), Arguments.string(usage_bin)))
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
