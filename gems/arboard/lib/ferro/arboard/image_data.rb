# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "ferro/arboard/ferro_arboard"

module Ferro
  module Arboard
    #--
    # SPDX-SnippetBegin
    # SPDX-License-Identifier: Apache-2.0 OR MIT
    # SPDX-SnippetCopyrightText: 2022 The Arboard contributors
    # SPDX-SnippetComment: ImageData's layout from arboard 3.7.0 src/common.rs:98-131
    #++

    class ImageData < Data.define(:width, :height, :bytes)
      include ByIdentity

      def debug
        Native.image_data_debug(width, height, bytes)
      end

      def into_owned_bytes
        bytes
      end

      def to_owned_img
        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
