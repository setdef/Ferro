# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"
require_relative "error"
require_relative "image_data"
require_relative "get"
require_relative "set"
require_relative "clear"

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: Clipboard's behavior and its docs from arboard 3.7.0
    #   src/lib.rs:36-174
    #++

    class Clipboard
      def get_text
        get.text
      end

      def set_text(text)
        set.text(text)
      end

      def set_html(html, alt_text)
        set.html(html, alt_text)
      end

      def get_image
        get.image
      end

      def set_image(image)
        set.image(image)
      end

      def clear
        clear_with.default
      end

      def clear_with
        Clear.__send__(:new, self)
      end

      def get
        Get.__send__(:new, self)
      end

      def set
        Set.__send__(:new, self)
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
