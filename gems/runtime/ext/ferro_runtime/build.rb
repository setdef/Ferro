# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "digest"
require "fileutils"
require "tmpdir"
require_relative "toolchain"

# How an extension builds on ferro-runtime's shared library: ferro-runtime's
# own, and each Ferro gem's whose extension links the library
# (gems/runtime/docs/contributors/design.md, "A gem that links the
# library"). Its extconf.rb finds the runtime's folder, loads this file from
# it, and hands rb_sys's makefile to #configure.
#
# A dependent's crate compiles against the library's crate, and rustc names
# each symbol of it with a hash that Cargo makes partly of the crate's path
# relative to the workspace's root (Cargo's SourceId::stable_hash). So the
# dependent's workspace holds a copy of the runtime's shared crates at the
# paths they have in the runtime's (SHARED), which #share writes, and the
# symbols the dependent's extension imports are the ones the runtime's
# library exports.
class FerroRuntimeBuild
  # Raised when a dependent can't build on the runtime it found; the message
  # says what to install.
  Refused = FerroRuntimeToolchain::Refused

  # The runtime's crates a dependent's workspace holds, at these paths
  # below the runtime's folder and its own: the shared library's crate, and
  # the patched magnus it compiles in, which vendor/patched_crates.rb writes
  # into the runtime's folder.
  SHARED = %w[ext/ferro_runtime_core vendor/magnus_runtime].freeze

  # Copies each of +folders+ from +source+ into +target+, at the same path
  # below each, leaving a folder whose files are the same as it is. A copy
  # keeps each file's time, so Cargo, which tracks a path package's files by
  # their times, compiles the copy only when the source changed, and the
  # shared target folder of a checkout serves both from one build.
  def self.copy(source, folders, target)
    folders.each do |folder|
      from = File.join(source, folder)
      raise Refused, "#{from} is missing" unless File.directory?(from)

      to = File.join(target, folder)
      next if File.directory?(to) && digest(to) == digest(from)

      FileUtils.rm_rf(to)
      FileUtils.mkdir_p(File.dirname(to))
      FileUtils.cp_r(from, to, preserve: true)
    end
  end

  # A digest of the names and contents of the files below +dir+.
  def self.digest(dir)
    files = Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort.select { |name| File.file?(File.join(dir, name)) }
    Digest::SHA256.hexdigest(files.map { |name| "#{name}\0#{Digest::SHA256.file(File.join(dir, name)).hexdigest}" }.join("\n"))
  end

  # [runtime] The runtime's folder.
  # [toolchain] This machine's FerroRuntimeToolchain.
  def initialize(runtime, toolchain: FerroRuntimeToolchain.of)
    @runtime = runtime
    @toolchain = toolchain
  end

  attr_reader :toolchain

  # In a checkout of the repository, writes the crates Ferro patches into
  # the runtime's vendor folder, from the submodules and patches at the
  # checkout's root (docs/contributors/design/repository.md, "A crate
  # patched in vendor/"). An installed runtime ships them.
  def write_patched_crates
    checkout = File.expand_path("../..", @runtime)
    patched_crates = File.join(checkout, "vendor", "patched_crates.rb")
    return unless File.file?(File.join(checkout, ".gitmodules")) && File.file?(patched_crates)

    require patched_crates
    begin
      PatchedCrates.new(root: checkout).write(@runtime)
    rescue PatchedCrates::Failure => e
      raise Refused, "#{e.message}\nA Gemfile line that installs the gem from git needs submodules: true."
    end
  end

  # The rustc the runtime's shared library was built with, as
  # Ferro::Runtime::RUSTC names it, from the runtime this build found.
  def rustc
    lib = File.join(@runtime, "lib")
    $LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
    require "ferro/runtime"
    Ferro::Runtime::RUSTC
  end

  # Raises Refused unless this machine builds a dependent of the runtime as
  # the runtime was built: with the very rustc it names, and on Windows x64
  # for Rust's gnullvm target with llvm-mingw's clang.
  def check!
    @toolchain.check!(rustc)
  end

  # Copies the runtime's shared crates into the dependent's folder +gem+,
  # where its Cargo.toml takes them.
  def share(gem)
    write_patched_crates
    self.class.copy(@runtime, SHARED, gem)
  end

  # Sets up rb_sys's makefile +r+ as every extension that links the
  # runtime's library builds: with <tt>cargo build</tt> rather than
  # <tt>cargo rustc</tt> (gems/runtime/docs/contributors/design.md, "How
  # Cargo is run"), the Cargo.lock it ships, the toolchain's target, and
  # what each gem's extconf.rb sets for Windows (the case-only RbConfig keys,
  # and a short target folder; docs/contributors/design/repository.md,
  # "Builds").
  def configure(r)
    r.use_cargo_build = true
    r.extra_cargo_args += ["--locked"]
    r.target = @toolchain.target if @toolchain.target
    ambiguous_keys.each { |key| r.env["RBCONFIG_#{key}"] = nil }
    target = short_target
    return unless target

    r.env["RB_SYS_CARGO_TARGET_DIR"] = target
    r.rubygems_clean_dirs += [target]
  end

  # Gives the Makefile's command the manifest and RB_SYS_EXTRA_CARGO_ARGS,
  # which rb_sys 0.9.130 puts in only where its command starts "cargo rustc"
  # (mkmf.rb:168-181, cargo_builder.rb:68-71), so that with
  # <tt>cargo build</tt> Cargo runs in the gem's workspace, --locked.
  def finish_makefile!(makefile = "Makefile")
    text = File.read(makefile)
    cargo = text.sub!(/^\tcargo build /,
      "\t$(CARGO) build $(RB_SYS_EXTRA_CARGO_ARGS) --manifest-path $(RB_SYS_CARGO_MANIFEST_DIR)/Cargo.toml ")
    raise Refused, "rb_sys wrote no \"cargo build\" command into the Makefile" unless cargo

    File.write(makefile, text)
  end

  # rb_sys's Makefile hands every RbConfig::CONFIG entry to rb-sys's build
  # script as RBCONFIG_<key>, and Windows' names for environment variables
  # ignore case, so keys that differ only in case arrive as one variable
  # with either value, and bindgen lost RubyInstaller's -DSIZEOF_RB_LEN_T=8
  # (docs/contributors/design/repository.md, "Builds"; ferro-dirs's
  # extconf.rb says more). rb_sys writes no line for a +nil+ value.
  private def ambiguous_keys
    return [] unless Gem.win_platform?

    RbConfig::CONFIG.keys.group_by(&:downcase).values.select { |keys| keys.size > 1 }.flatten
  end

  # MinGW's archiver fails on a path of 260 characters or more, so a deep
  # ./target builds in a short folder instead
  # (docs/contributors/design/repository.md, "Long paths on Windows").
  private def short_target
    return unless Gem.win_platform? && !ENV.key?("RB_SYS_CARGO_TARGET_DIR") && File.join(Dir.pwd, "target").size > 100

    candidate = File.join(Dir.tmpdir, "ferro-#{Digest::SHA256.hexdigest(Dir.pwd)[0, 8]}")
    candidate if candidate.size <= 100 && candidate.match?(%r{\A[\w:/.~-]+\z})
  end
end
