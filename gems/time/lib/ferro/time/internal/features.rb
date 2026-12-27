# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

module Ferro
  module Time
    class Features # :nodoc:
      RECORD = "ferro_time_features"

      class Missing < StandardError; end # :nodoc:

      def self.read(folder)
        new(File.readlines(File.join(folder, RECORD), chomp: true))
      end

      def self.installed(time_dir)
        # RBS declares neither that RubyGems enumerates the installed specs
        # nor what is read from each, so this asserts both.
        specs = _ = Gem::Specification #: Enumerable[_InstalledSpec]
        spec = specs.find { |each| each.name == "ferro-time" && each.full_gem_path == time_dir }
        folders = [spec&.extension_dir, File.join(time_dir, "lib")].compact.map { |dir| File.join(dir, "ferro", "time") }
        folder = folders.find { |dir| File.file?(File.join(dir, RECORD)) }
        raise Missing, "ferro-time in #{time_dir} records no features: install ferro-time again" unless folder

        read(folder)
      end

      attr_reader :names

      def initialize(names)
        @names = names
      end

      def cargo_features
        names.map { |name| "ferro_time_dylib/#{name}" }
      end

      def write(folder)
        File.write(File.join(folder, RECORD), names.map { |name| "#{name}\n" }.join)
      end

      def makefile_rules
        <<~MAKE

          # The features time's shared library was built with, beside the
          # extension (lib/ferro/time/internal/features.rb).
          install-ferro-time-features: install-so
          \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
          \t$(INSTALL_DATA) #{RECORD} $(RUBYARCHDIR)

          install: install-ferro-time-features
        MAKE
      end

      def check!(gem_name, installed)
        return if names.sort == installed.sort

        raise LoadError, "ferro-time is installed #{Features.new(installed).description}, " \
          "and #{gem_name} was built #{description}: install #{gem_name} again"
      end

      def description
        names.empty? ? "without features" : "with #{names.join(', ')}"
      end
    end

    private_constant :Features
  end
end
