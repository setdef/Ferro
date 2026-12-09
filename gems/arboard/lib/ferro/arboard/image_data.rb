# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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
        return bytes if bytes.frozen? && bytes.encoding == Encoding::BINARY && bare_string?(bytes)

        # Where Ruby's String lengths are a 32-bit C long, as on Windows, every
        # copy Ruby makes of a whole String of 2**31 - 1 bytes, its longest,
        # by String#b, String.new on Ruby 4.1, or dup of a subclass, ends the
        # process, so the native layer copies it (binary_copy explains why).
        # Ruby 4.0's String#freeze raises ArgumentError for such a String, so
        # Kernel#freeze freezes it, as String#freeze does but for resizing
        # the buffer, which is what raises.
        Kernel.instance_method(:freeze).bind_call(Native.binary_copy(bytes))
      end

      private def bare_string?(string)
        # Ruby's dup of a subclass's instance, or of a String with instance
        # variables, copies it through String#replace instead of sharing its
        # bytes, which ends the process for 2**31 - 1 bytes where lengths are
        # 32 bits (binary_copy explains why), so ImageData keeps neither.
        string.instance_of?(String) && string.instance_variables.empty?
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
