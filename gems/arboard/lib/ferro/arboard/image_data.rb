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

    # The pixels of an image, as the clipboard trades them.
    #
    # Every platform stores clipboard images differently: an NSImage on
    # macOS, a PNG on Linux, a device-independent bitmap on Windows.
    # Converting between them and your own pixels is fiddly, lossy work.
    #
    # This value holds the one layout arboard converts to and from: four
    # bytes per pixel (red, green, blue, alpha), in row-major order from
    # the top-left corner. The fifth byte starts the pixel just right of
    # the first one (x=1, y=0). A 3 by 3 image is <tt>3 * 3 * 4 = 36</tt>
    # bytes.
    #
    # Use it to copy a rendered chart, a screenshot, or a generated
    # thumbnail, or to read what the user copied from an image editor.
    #
    # Mirrors arboard's +ImageData+ (<tt>src/common.rs:98-131</tt>). Its
    # helpers #into_owned_bytes and #to_owned_img turn borrowed bytes into
    # owned ones; a Ruby String is always owned, so each answers what the
    # image already holds.
    #
    # === Examples
    #
    #   # A 2 by 1 image: a red pixel, then a green one.
    #   bytes = [255, 0, 0, 255, 0, 255, 0, 255].pack("C*")
    #   image = Ferro::Arboard::ImageData.new(width: 2, height: 1, bytes:)
    #   Ferro::Arboard::Clipboard.new.set_image(image)
    #
    #   image = Ferro::Arboard::Clipboard.new.get_image
    #   red, green, blue, alpha = image.bytes.unpack("C4")
    class ImageData < Data.define(:width, :height, :bytes)
      ##
      # :attr_reader: width
      # The image's width in pixels.

      ##
      # :attr_reader: height
      # The image's height in pixels.

      ##
      # :attr_reader: bytes
      # The pixels as a binary String: four bytes (red, green, blue, alpha)
      # per pixel, row by row from the top-left corner.

      # The +Debug+ text arboard derives for +ImageData+
      # (<tt>src/common.rs:126</tt>), formatted by Rust: each field, with
      # the bytes as a list of numbers. +inspect+ stays Data's. Raises
      # +RangeError+ or +TypeError+ for a field arboard's struct could not
      # hold, such as a negative width.
      #
      # === Example
      #
      #   Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: [255, 0, 0, 255].pack("C*")).debug
      #   # => "ImageData { width: 1, height: 1, bytes: [255, 0, 0, 255] }"
      def debug
        Native.image_data_debug(width, height, bytes)
      end

      # The image's bytes. Rust's +into_owned_bytes+ turns bytes that
      # borrow from another buffer into owned ones; a Ruby String always
      # owns what it holds. The Rust method takes +self+, but a frozen
      # image is not consumed, so it can be used again. Mirrors arboard's
      # <tt>ImageData::into_owned_bytes</tt> (<tt>src/common.rs:135-139</tt>).
      #
      # === Example
      #
      #   image = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: [255, 0, 0, 255].pack("C*"))
      #   image.into_owned_bytes.equal?(image.bytes) # => true
      def into_owned_bytes
        bytes
      end

      # The image itself. Rust's +to_owned_img+ copies an image that
      # borrows its bytes into one that owns them; a Ruby image always owns
      # its bytes, and is frozen. Mirrors arboard's
      # <tt>ImageData::to_owned_img</tt> (<tt>src/common.rs:141-149</tt>).
      #
      # === Example
      #
      #   image = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: [255, 0, 0, 255].pack("C*"))
      #   image.to_owned_img.equal?(image) # => true
      def to_owned_img
        self
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
