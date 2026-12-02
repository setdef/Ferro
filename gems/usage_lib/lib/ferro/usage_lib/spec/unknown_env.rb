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
    # SPDX-SnippetComment: SpecUnknownEnv, usage-lib 7.5.0 src/spec/unknown_env.rs:35-212
    #++

    class SpecUnknownEnv
      include Model::Owned
      private_class_method :allocate

      def unknown(spec, names)
        Native.unknown_env_unknown(self, spec, Arguments.strings(names))
      end
    end

    class Spec
      module UnknownEnv
        SpecUnknownEnv = UsageLib::SpecUnknownEnv

        def self.declared_env_names(spec)
          Native.declared_env_names(spec)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
