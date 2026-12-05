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
        # it (https://github.com/setdef/Ferro/blob/trunk/gems/arboard/docs/contributors/design.md, "ImageData"). Steep
        # checks this method and its super against Object's initialize, as
        # the core signatures give Data none; sig/ declares the shape as
        # self.new, as rbs:parity asks of a Data class.
        #
        # A Ruby method refuses an argument of the wrong class where it is
        # given, as Rust's compiler refuses a field of the wrong type where
        # the struct is built, so the image does too: nothing that holds a
        # wrong member exists.
        super(width: integer(width), height: integer(height), bytes: frozen_binary(implicit_string(bytes))) # steep:ignore UnexpectedKeywordArgument
      end

      def debug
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
        return bytes if bytes.frozen? && bytes.encoding == Encoding::BINARY

        # Ruby 4.0 on Windows, where a C long is 32 bits, ends the process in
        # String#b of a String of 2**31 - 1 bytes, its longest, and raises
        # ArgumentError in String#freeze of one. String.new with an encoding
        # copies the same bytes to a plain String as String#b does, without
        # the crash, and Kernel#freeze freezes it, as String#freeze does but
        # for resizing the buffer, which is what raises.
        Kernel.instance_method(:freeze).bind_call(String.new(bytes, encoding: Encoding::BINARY))
      end

      private def integer(value)
        raise TypeError, "no implicit conversion of #{value.class} into Integer" unless value.is_a?(Integer)

        value
      end

      private def implicit_string(value)
        String.try_convert(value) or begin
          given = [nil, true, false].include?(value) ? value.inspect : value.class
          raise TypeError, "no implicit conversion of #{given} into String"
        end
      end
    end

    #--
    # SPDX-SnippetEnd
    #++
  end
end
