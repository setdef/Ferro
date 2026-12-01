# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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
    # SPDX-SnippetComment: Set's methods and their docs from arboard 3.7.0
    #   src/lib.rs:215-264
    #++

    class Set
      include Builder

      private_class_method :new

      def initialize(clipboard) # :nodoc:
        @clipboard = clipboard
        @no_clone = Native.no_clone
        @selection = nil
        @wait = nil
        @exclude_from_history = false
        @exclude_from_monitoring = false
        @exclude_from_cloud = false
        @consumed_by = nil
      end

      def text(text)
        consume("Set#text")
        @clipboard.__send__(:native_set_text, text, options)
      end

      def html(html, alt_text)
        consume("Set#html")
        @clipboard.__send__(:native_set_html, html, alt_text, options)
      end

      def image(image)
        consume("Set#image")
        raise TypeError, "wrong argument type #{image.class} (expected #{ImageData})" unless image.is_a?(ImageData)

        @clipboard.__send__(:native_set_image, *image.__send__(:dimensions), image.bytes, options)
      end

      def file_list(paths)
        consume("Set#file_list")
        list = Array.try_convert(paths) or raise TypeError, "no implicit conversion of #{paths.class} into Array"
        @clipboard.__send__(:native_set_file_list, list.map { |path| File.path(path) }, options)
      end

      private def options
        wait = @wait
        wait -= Process.clock_gettime(Process::CLOCK_MONOTONIC) if wait.is_a?(Float)
        [@selection, wait, @exclude_from_history, @exclude_from_monitoring, @exclude_from_cloud]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
