# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and percent-encoding's shared library run on the shared
# library of std that ferro-std puts in the process, and the extension on
# the ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require_relative "percent_encoding/version"

module Ferro
  module PercentEncoding
    # Windows finds the DLL the extension imports, percent-encoding's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/percent_encoding/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "percent_encoding"), "ferro_percent_encoding",
        $LOAD_PATH.resolve_feature_path("ferro/percent_encoding/ferro_percent_encoding")
      )
    )
  end
end

require "ferro/percent_encoding/ferro_percent_encoding"
require_relative "percent_encoding/ascii_set"
require_relative "percent_encoding/percent_encode"
require_relative "percent_encoding/percent_decode"

module Ferro
  module PercentEncoding
    private_constant :Native

    def self.percent_encode_byte(byte)
      Native.percent_encode_byte(byte)
    end

    def self.percent_encode(input, ascii_set)
      PercentEncode.__send__(:new, Native.percent_encode(input, ascii_set))
    end

    def self.utf8_percent_encode(input, ascii_set)
      PercentEncode.__send__(:new, Native.utf8_percent_encode(input, ascii_set))
    end

    def self.percent_decode(input)
      PercentDecode.__send__(:new, Native.percent_decode(input))
    end

    def self.percent_decode_str(input)
      PercentDecode.__send__(:new, Native.percent_decode_str(input))
    end
  end
end
