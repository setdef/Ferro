# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The features ferro-time's shared library of time was built with, which a
# gem that uses the library has to build it with too, since Cargo hashes a
# crate's features into the names of the symbols the gem's extension imports
# (docs/contributors/design/cargo-features.md). ferro-time's extconf.rb
# records them, and installs the record beside the extension. A gem that uses
# the library reads that record as it builds, records what it built with the
# same way, and compares that with Ferro::Time::FEATURES as it is required
# (gems/time/docs/contributors/design.md, "A gem that uses ferro-time").
class FerroTimeFeatures
  # The record's file name.
  RECORD = "ferro_time_features"

  # Raised when the record of the installed ferro-time is not beside it.
  class Missing < StandardError; end

  # The features recorded in +folder+.
  def self.read(folder)
    new(File.readlines(File.join(folder, RECORD), chomp: true))
  end

  # The features of the ferro-time in +time_dir+: recorded beside its
  # extension, in the folder RubyGems installs extensions to, or in the
  # lib/ of a checkout.
  def self.installed(time_dir)
    spec = Gem::Specification.find { |each| each.name == "ferro-time" && each.full_gem_path == time_dir }
    folders = [spec&.extension_dir, File.join(time_dir, "lib")].compact.map { |dir| File.join(dir, "ferro", "time") }
    folder = folders.find { |dir| File.file?(File.join(dir, RECORD)) }
    raise Missing, "ferro-time in #{time_dir} records no features: install ferro-time again" unless folder

    read(folder)
  end

  # The features, by the names ferro-time's Cargo.toml gives them.
  attr_reader :names

  def initialize(names)
    @names = names
  end

  # What a build of an extension that uses the library hands Cargo as
  # <tt>--features</tt>.
  def cargo_features
    names.map { |name| "ferro_time_dylib/#{name}" }
  end

  # Records the features in the build folder +folder+.
  def write(folder)
    File.write(File.join(folder, RECORD), names.map { |name| "#{name}\n" }.join)
  end

  # The Makefile rules that install the record beside the extension, which
  # extconf.rb appends to the Makefile it wrote.
  def makefile_rules
    <<~MAKE

      # The features time's shared library was built with, beside the
      # extension (ext/ferro_time/features.rb).
      install-ferro-time-features: install-so
      \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)
      \t$(INSTALL_DATA) #{RECORD} $(RUBYARCHDIR)

      install: install-ferro-time-features
    MAKE
  end

  # Raises LoadError where the gem +gem_name+, whose build recorded these
  # features, meets a ferro-time whose library was built with +installed+.
  def check!(gem_name, installed)
    return if names.sort == installed.sort

    raise LoadError, "ferro-time is installed #{FerroTimeFeatures.new(installed).description}, " \
      "and #{gem_name} was built #{description}: install #{gem_name} again"
  end

  # The features as a message words them.
  def description
    names.empty? ? "without features" : "with #{names.join(', ')}"
  end
end
