# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"
require_relative "internal/builder"
require_relative "error"

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: Clear's method and its docs from arboard 3.7.0
    #   src/lib.rs:266-278
    #++

    class Clear
      include Builder

      private_class_method :new

      def initialize(clipboard) # :nodoc:
        @clipboard = clipboard
        @no_clone = Native.no_clone
        @consumed_by = nil
      end

      def default
        consume("Clear#default")
        @clipboard.__send__(:native_clear, nil)
      end

      private def settings
        nil
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
