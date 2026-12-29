# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "rbconfig"

module Ferro
  module Std
    class LibraryFeatures # :nodoc:
      class Missing < StandardError; end # :nodoc:

      def self.read(gem_name, folder)
        file = File.join(folder, new(gem_name, []).record)
        new(gem_name, File.readlines(file, chomp: true))
      end

      def self.installed(gem_name, gem_dir, specs: _ = Gem::Specification, abi: RbConfig::CONFIG["ruby_version"])
        spec = specs.find { |each| each.name == gem_name && each.full_gem_path == gem_dir }
        own = File.join("ferro", gem_name.delete_prefix("ferro-"))
        lib = File.join(gem_dir, "lib", own)
        # A precompiled gem has an extension for each Ruby ABI, in a folder
        # named for it (tasks/platform_gem.rb in the repository).
        folders = [(File.join(spec.extension_dir, own) if spec), File.join(lib, abi), lib].compact
        folder = folders.find { |dir| File.file?(File.join(dir, new(gem_name, []).record)) }
        raise Missing, "#{gem_name} in #{gem_dir} records no features: install #{gem_name} again" unless folder

        read(gem_name, folder)
      end

      attr_reader :names

      def initialize(gem_name, names)
        @gem_name = gem_name
        @names = names
      end

      def record
        "#{crate}_features"
      end

      def cargo_features
        names.map { |name| "#{crate}_dylib/#{name}" }
      end

      def write(folder)
        File.write(File.join(folder, record), names.map { |name| "#{name}\n" }.join)
      end

      def makefile_rules
        <<~MAKE

          # The features the gem's shared library was built with, beside the
          # extension (lib/ferro/std/internal/library_features.rb in ferro-std).
          install-library-features: install-so
          \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
          \t$(INSTALL_DATA) #{record} $(RUBYARCHDIR)

          install: install-library-features
        MAKE
      end

      def check!(dependent, installed)
        return if names.sort == installed.sort

        raise LoadError, "#{@gem_name} is installed #{LibraryFeatures.new(@gem_name, installed).description}, " \
          "and #{dependent} was built #{description}: install #{dependent} again, from source"
      end

      def description
        names.empty? ? "without features" : "with #{names.join(', ')}"
      end

      private def crate
        @gem_name.tr("-", "_")
      end
    end

    private_constant :LibraryFeatures
  end
end
