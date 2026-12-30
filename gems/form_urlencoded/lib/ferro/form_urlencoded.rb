# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension and form_urlencoded's shared library run on the shared
# library of std that ferro-std puts in the process, the extension on the
# ones of rb-sys, bytes, and magnus that ferro-rb_sys, ferro-bytes, and
# ferro-magnus put there, and the library on the one of percent-encoding
# that ferro-percent_encoding puts there.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/percent_encoding"
require_relative "form_urlencoded/version"

module Ferro
  module FormUrlencoded
    # Windows finds the DLL the extension imports, form_urlencoded's,
    # only in a folder added to its DLL search, so the extension's folder
    # goes there before Ruby loads the extension, by the means ferro-std
    # uses for its own (gems/form_urlencoded/docs/contributors/design.md,
    # "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "form_urlencoded"), "ferro_form_urlencoded",
        $LOAD_PATH.resolve_feature_path("ferro/form_urlencoded/ferro_form_urlencoded")
      )
    )
  end
end

require "ferro/form_urlencoded/ferro_form_urlencoded"
require_relative "form_urlencoded/internal/arguments"
require_relative "form_urlencoded/internal/loan"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT OR Apache-2.0
  # SPDX-SnippetCopyrightText: 2013-2016 The rust-url developers
  # SPDX-SnippetComment: the form_urlencoded crate's functions from
  #   form_urlencoded 1.2.3 src/lib.rs:31-124
  #++

  module FormUrlencoded
    def self.parse(input)
      Parse.__send__(:new, Native.form_parse(input))
    end

    def self.byte_serialize(input)
      ByteSerialize.__send__(:new, input)
    end
  end

  #--
  # SPDX-SnippetEnd
  #++
end

require_relative "form_urlencoded/target"
require_relative "form_urlencoded/parse"
require_relative "form_urlencoded/parse_into_owned"
require_relative "form_urlencoded/byte_serialize"
require_relative "form_urlencoded/serializer"

module Ferro
  module FormUrlencoded
    private_constant :Native, :Arguments, :Loan
  end
end
