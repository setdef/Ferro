# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The extension runs on the shared libraries of std, rb-sys, bytes, magnus,
# and libc that ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, and
# ferro-libc put in the process; macOS records in it the library of libc,
# though it imports nothing from it.
require "ferro/std"
require "ferro/rb_sys"
require "ferro/bytes"
require "ferro/magnus"
require "ferro/libc"
require_relative "dirs/version"
require "ferro/dirs/ferro_dirs"

module Ferro
  module Dirs
    private_constant :Native

    def self.home_dir
      Native.home_dir
    end

    def self.cache_dir
      Native.cache_dir
    end

    def self.config_dir
      Native.config_dir
    end

    def self.config_local_dir
      Native.config_local_dir
    end

    def self.data_dir
      Native.data_dir
    end

    def self.data_local_dir
      Native.data_local_dir
    end

    def self.executable_dir
      Native.executable_dir
    end

    def self.preference_dir
      Native.preference_dir
    end

    def self.runtime_dir
      Native.runtime_dir
    end

    def self.state_dir
      Native.state_dir
    end

    def self.audio_dir
      Native.audio_dir
    end

    def self.desktop_dir
      Native.desktop_dir
    end

    def self.document_dir
      Native.document_dir
    end

    def self.download_dir
      Native.download_dir
    end

    def self.font_dir
      Native.font_dir
    end

    def self.picture_dir
      Native.picture_dir
    end

    def self.public_dir
      Native.public_dir
    end

    def self.template_dir
      Native.template_dir
    end

    def self.video_dir
      Native.video_dir
    end
  end
end
