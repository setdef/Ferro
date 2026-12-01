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

      def initialize(width:, height:, bytes:) # steep:ignore MethodParameterMismatch
        # A copy that shares a String with its original must not change it,
        # as Rust's Clone of the image copies its bytes, so the image holds
        # them frozen, and binary, as the translation table's bytes row has
        # it (https://github.com/setdef/Ferro/blob/trunk/doc/contributors/design/gems/arboard.md, "ImageData"). Steep
        # checks this method and its super against Object's initialize, as
        # the core signatures give Data none; sig/ declares the shape as
        # self.new, as rbs:parity asks of a Data class.
        super(width:, height:, bytes: frozen_binary(bytes)) # steep:ignore UnexpectedKeywordArgument
      end

      def debug
        width, height = dimensions
        Native.image_data_debug(width, height, bytes)
      end

      def into_owned_bytes
        bytes.dup
      end

      def to_owned_img
        self
      end

      private def marshal_dump
        [width, height, bytes]
      end

      private def marshal_load(members)
        # Marshal builds a Data value without its initialize, which would
        # leave the copy's bytes unfrozen.
        width, height, bytes = members
        initialize(width:, height:, bytes:) # steep:ignore UnexpectedKeywordArgument
      end

      private def frozen_binary(bytes)
        if bytes.is_a?(String)
          (bytes.frozen? && bytes.encoding == Encoding::BINARY) ? bytes : bytes.b.freeze
        else
          bytes.frozen? ? bytes : bytes.dup.freeze
        end
      end

      private def dimensions
        [width, height].each do |value|
          raise TypeError, "no implicit conversion of #{value.class} into Integer" unless value.is_a?(Integer)
        end
        [width, height]
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
