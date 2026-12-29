# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

# The extension and rfd's shared library run on the shared library of std that
# ferro-std puts in the process, and on the one of each crate rfd's program
# contains that another Ferro gem holds. A gem whose crate the running system's Ferro gems don't
# use loads nothing (docs/contributors/design/repository.md, "A crate that
# only some systems use").
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/log"
require "ferro/percent_encoding"
require "ferro/bitflags"
require "ferro/cfg_if"
require "ferro/libc"
require "ferro/rustix"
require "ferro/smallvec"
require "ferro/memchr"
require "ferro/futures_core"
require "ferro/futures_io"
require "ferro/pin_project_lite"
require "ferro/objc2"
require "ferro/block2"
require "ferro/dispatch2"
require "ferro/objc2_core_foundation"
require "ferro/objc2_foundation"
require "ferro/objc2_core_graphics"
require "ferro/objc2_uniform_type_identifiers"
require "ferro/objc2_app_kit"
require "ferro/windows_link"
require "ferro/windows_sys"
require "ferro/raw_window_handle"
require_relative "rfd/version"

module Ferro
  module Rfd
    # Windows finds the DLL the extension imports, rfd's, only in a folder
    # added to its DLL search, so the extension's folder goes there before
    # Ruby loads the extension, by the means ferro-std uses for its own
    # (gems/rfd/docs/contributors/design.md, "Where the library is found").
    dll_folders = Ferro::Std.const_get(:DllFolders)
    dll_folders.for_this_process.add(
      dll_folders.native_folder(
        File.join(File.dirname(File.expand_path(__FILE__)), "rfd"), "ferro_rfd", $LOAD_PATH.resolve_feature_path("ferro/rfd/ferro_rfd")
      )
    )
  end
end

require "ferro/rfd/ferro_rfd"
require_relative "rfd/error"
require_relative "rfd/internal/data_members"
require_relative "rfd/message_level"
require_relative "rfd/message_buttons"
require_relative "rfd/message_dialog_result"
require_relative "rfd/file_handle"
require_relative "rfd/future"
require_relative "rfd/file_dialog"
require_relative "rfd/async_file_dialog"
require_relative "rfd/message_dialog"
require_relative "rfd/async_message_dialog"
require_relative "rfd/apple"

module Ferro
  #--
  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
  # SPDX-SnippetComment: the crate overview from rfd 0.18.0 src/lib.rs:1-86
  #++

  module Rfd
    private_constant :PLATFORM, :Native

    FEATURES = Native.features.map(&:-@).freeze

    def self.string(value) # :nodoc:
      string = String.try_convert(value)
      raise TypeError, "no implicit conversion of #{value.nil? ? 'nil' : value.class} into String" unless string

      Native.check_string(string)
      return string if string.frozen?

      # Where Ruby's String lengths are a 32-bit C long, as on Windows, every
      # copy Ruby makes of a whole String of 2**31 - 1 bytes, its longest,
      # by String.new on Ruby 4.1, String#b, or dup of a subclass, ends the
      # process, so the native layer copies it (binary_copy explains why).
      # Ruby 4.0's String#-@ and String#freeze raise ArgumentError for such a
      # String, since both resize the buffer, so Kernel#freeze freezes the
      # copy without that resize.
      copy = Native.binary_copy(string).force_encoding(string.encoding)
      Kernel.instance_method(:freeze).bind_call(copy)
    end
    private_class_method :string

    def self.path(value) # :nodoc:
      path = -File.path(value)
      Native.check_path(path)
      path
    end
    private_class_method :path

    def self.bool(value) # :nodoc:
      return true if true.equal?(value)
      return false if false.equal?(value)

      named = value.nil? ? "nil" : value.class
      raise TypeError, "no implicit conversion of #{named} into true or false"
    end
    private_class_method :bool

    def self.parent_pair(parent) # :nodoc:
      window = handle_read { parent.window_handle }
      display = handle_read { parent.display_handle }
      Native.parent(window, display)
    end
    private_class_method :parent_pair

    def self.handle_read
      # rfd keeps a handle only where reading it succeeds
      # (src/file_dialog.rs:105-106).
      yield
    rescue Ferro::RawWindowHandle::HandleError
      nil
    end
    private_class_method :handle_read

    def self.filter(name, extensions) # :nodoc:
      list = Array.try_convert(extensions)
      raise TypeError, "no implicit conversion of #{extensions.class} into Array" unless list

      name = string(name)
      extensions = list.map { |extension| string(extension.to_s) }.freeze
      [name, extensions]
    end
    private_class_method :filter
  end

  #--
  # SPDX-SnippetEnd
  #++
end

module Ferro
  module Rfd
    DataMembers.resolve
    private_constant :DataMembers
  end
end
