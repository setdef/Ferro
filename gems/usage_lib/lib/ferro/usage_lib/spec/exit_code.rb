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
    # SPDX-SnippetComment: SpecExitCode and effective_exit_codes, usage-lib 7.4.1 src/spec/exit_code.rs:29-115
    #++

    class SpecExitCode
      include Model::Owned
      private_class_method :allocate
    end

    def self.effective_exit_codes(spec, path)
      Native.effective(:exit_codes, spec, Array(path))
    end

    def self.effective_exit_codes_ref(spec, path)
      effective_exit_codes(spec, path)
    end

    class Spec
      module ExitCode
        SpecExitCode = UsageLib::SpecExitCode

        def self.effective_exit_codes(spec, path)
          UsageLib.effective_exit_codes(spec, path)
        end

        def self.effective_exit_codes_ref(spec, path)
          UsageLib.effective_exit_codes_ref(spec, path)
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
