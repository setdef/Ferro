# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Std
    class DllFolders # :nodoc:
      LOADERS = %w[ferro_std_load_library ferro_std_system_unwinder].freeze

      def self.for_this_process
        new(windows: Gem.win_platform?, load_library: -> (path) { Native.load_library(path) })
      end

      def self.require_loaders(folder)
        return unless folder

        LOADERS.each do |name|
          extension = File.join(folder, "#{name}.#{RbConfig::CONFIG['DLEXT']}")
          require extension if File.file?(extension)
        end
        nil
      end

      def self.native_folder(own, name, resolved, abi: RbConfig::CONFIG["ruby_version"], dlext: RbConfig::CONFIG["DLEXT"])
        # A precompiled gem's loader is a Ruby file in the extension's place,
        # which requires the extension from the folder of the Ruby's ABI
        # beside it (tasks/platform_gem.rb in the repository).
        return File.join(own, abi) if File.file?(File.join(own, "#{name}.rb"))
        return own if File.file?(File.join(own, "#{name}.#{dlext}"))

        _, path = resolved
        File.dirname(path) if path
      end

      def initialize(windows:, load_library:)
        @windows = windows
        @load_library = load_library
      end

      def add(folder)
        return unless @windows && folder

        Dir.glob("*.dll", base: folder).sort.each { |name| load_dll(File.join(folder, name).tr("/", "\\")) }
        nil
      end

      private def load_dll(path)
        error = @load_library.call(path)
        raise LoadError, "Windows can't load #{path} (error #{error})" unless error.zero?
      end
    end
  end
end
