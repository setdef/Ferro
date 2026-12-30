# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"
require_relative "internal/builder"
require_relative "error"
require_relative "image_data"

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: Get's methods and their docs from arboard 3.7.0
    #   src/lib.rs:176-213
    #++

    class Get
      include Builder

      private_class_method :new

      def initialize(clipboard) # :nodoc:
        @clipboard = clipboard
        @no_clone = Native.no_clone
        @selection = nil
        @consumed_by = nil
      end

      def text
        consume("Get#text")
        @clipboard.__send__(:native_get_text, @selection)
      end

      def image
        consume("Get#image")
        width, height, bytes = @clipboard.__send__(:native_get_image, @selection)
        ImageData.new(width:, height:, bytes: bytes.freeze)
      end

      def html
        consume("Get#html")
        @clipboard.__send__(:native_get_html, @selection)
      end

      def file_list
        consume("Get#file_list")
        @clipboard.__send__(:native_get_file_list, @selection)
      end

      private def settings
        @selection
      end

      private def keep(selection)
        @selection = selection
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
