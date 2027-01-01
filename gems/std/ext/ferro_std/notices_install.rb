# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "fileutils"
require "shellwords"
require_relative "crates"
require_relative "notices"

# Gathers the license notices of the crates that an install from source
# compiles, in the build folder, and has make install them beside the
# extension (gems/std/docs/contributors/design.md, "License notices").
# An install that can't gather them goes on, and the file it installs says so.
class FerroStdNoticesInstall
  # The folder of the notices, in the build folder and beside the extension.
  FOLDER = "licenses"

  # Cargo's flags that change which crates a build has, or what Cargo may
  # change or download to answer, with those of them that take a value.
  FLAGS = %w[--locked --offline --frozen --all-features --no-default-features].freeze
  WITH_VALUE = %w[--features -F --config].freeze

  # What an extconf.rb's <tt>create_rust_makefile</tt> does once ferro-std's
  # toolchain is loaded: what rb_sys's does, and then the notices. So every
  # release of every gem that builds with the toolchain has them.
  module Makefile
    # As rb_sys's method, whose block takes the configuration.
    def create_rust_makefile(target)
      config = nil
      super do |given|
        config = given
        yield given if block_given?
      end
      FerroStdNoticesInstall.new(File.expand_path($srcdir), config).add_to_makefile
    end
  end

  # [source] The folder of the gem's extconf.rb, and of its Cargo.toml.
  # [config] The configuration that rb_sys gave extconf.rb's block, which
  #   answers +features+, +extra_cargo_args+, and +target+.
  # [build] The folder that make runs in.
  # [crates] What answers the crates a build links, as FerroStdCrates does.
  def initialize(source, config, build: Dir.pwd, env: ENV, crates: FerroStdCrates)
    @source = source
    @config = config
    @folder = File.join(build, FOLDER)
    @makefile = File.join(build, "Makefile")
    @env = env
    @crates = crates
  end

  # Gathers the notices, and adds the rule that installs them to the Makefile,
  # unless the extension links no crate, as ferro-std's doesn't.
  def add_to_makefile
    FileUtils.rm_rf(@folder)
    gather
    files = Dir.exist?(@folder) ? Dir.children(@folder).sort : []
    File.write(@makefile, rule(files), mode: "a") unless files.empty?
  end

  # Cargo's flags for the crates that this build has. rb_sys's Makefile takes
  # the two variables in place of what extconf.rb gave it.
  def options
    given = @env["RB_SYS_EXTRA_CARGO_ARGS"]&.shellsplit || @config.extra_cargo_args
    features = @env["RB_SYS_CARGO_FEATURES"] || @config.features.join(",")
    [*flags_in(given), *(["--features", features] unless features.empty?)]
  end

  private def gather
    warn "Reading the licenses of the crates that the extension links. Cargo downloads the ones it lacks."
    packages = @crates.of(File.join(@source, "Cargo.toml"), target: @config.target, options:).linked
    write(FerroStdNotices.new(packages, shipped)) unless packages.empty?
  rescue => e
    warn "The notices of the crates can't be gathered: #{e.message}"
    save(FerroStdNotices::FILE, failed(e))
  end

  private def write(notices)
    missing = notices.missing_licenses.filter_map do |license, packages|
      save("#{license}.txt", notices.license_source(license, packages).last)
      nil
    rescue FerroStdNotices::Missing => e
      e.message
    end
    save(FerroStdNotices::FILE, [notices.to_s, *(textless(missing) unless missing.empty?)].join("\n"))
  end

  private def save(name, text)
    FileUtils.mkdir_p(@folder)
    File.binwrite(File.join(@folder, name), text)
  end

  # The licenses whose texts the gem has for its own files.
  private def shipped
    Dir.glob("*.txt", base: File.expand_path("../../LICENSES", @source)).map { |name| File.basename(name, ".txt") }
  end

  private def flags_in(arguments)
    arguments.each_with_index.flat_map do |argument, index|
      next argument if FLAGS.include?(argument) || argument.start_with?("--features=", "--config=")

      WITH_VALUE.include?(argument) ? arguments[index, 2] : []
    end
  end

  private def textless(missing)
    "## License texts that no package has\n\n#{missing.map { |message| "- #{message}" }.join("\n")}\n"
  end

  private def failed(error)
    <<~MARKDOWN
      # Third-party notices

      This gem's compiled extension links crates whose licenses and notices
      the install could not gather:

          #{error.message.gsub("\n", "\n    ")}

      The gem's Cargo.lock lists the crates. Install the gem again from
      source to gather their notices.
    MARKDOWN
  end

  # The notices are in place before rb_sys's Makefile cleans up, which comes
  # after install-so.
  private def rule(files)
    <<~MAKE

      # The license notices of the crates that the extension links, beside it
      # (ferro-std's notices_install.rb).
      install-ferro-notices:
      \t$(ECHO) installing license notices to $(RUBYARCHDIR)/#{FOLDER}
      \t$(Q) $(MAKEDIRS) $(RUBYARCHDIR)/#{FOLDER}
      \t$(INSTALL_DATA) #{files.map { |name| %("#{FOLDER}/#{name}") }.join(' ')} $(RUBYARCHDIR)/#{FOLDER}

      install-so: install-ferro-notices
    MAKE
  end
end

# extconf.rb calls create_rust_makefile on the main object, so the method is
# that object's alone, and rb_sys's stays as it is.
TOPLEVEL_BINDING.receiver.extend(FerroStdNoticesInstall::Makefile)
