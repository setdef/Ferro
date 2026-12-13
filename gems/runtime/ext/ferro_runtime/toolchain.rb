# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "open3"
require "rbconfig"

# What extconf.rb checks before it builds ferro-runtime, and what it builds
# with: the one rustc release every Ferro gem builds with, and on Windows
# x64, Rust's gnullvm target and the clang that links for it
# (docs/contributors/adr/007.md, items 3 and 6). Each fact about the
# machine comes in as a value, so a test gives it any machine's.
class FerroRuntimeToolchain
  # Raised when this machine can't build the gem; the message says what
  # to install.
  class Refused < StandardError; end

  # The rustc release every Ferro gem builds with: mise.toml's pin, which
  # a test of the repository holds this to.
  RUST = "1.100.1"

  # The llvm-mingw release mise.toml pins for Windows x64, whose clang
  # links for Rust's gnullvm target.
  LLVM_MINGW = "20261202"

  # Rust's target for Windows x64. Rust's other MinGW target,
  # x86_64-pc-windows-gnu, builds a standard library that needs GCC's
  # runtime DLL, libgcc_s_seh-1.dll.
  WINDOWS_X64 = "x86_64-pc-windows-gnullvm"

  # The linker Rust's gnullvm target runs, which llvm-mingw provides.
  CLANG = "x86_64-w64-mingw32-clang"

  # [rustc_version] What <tt>rustc -V</tt> prints.
  # [windows_x64] Whether the Ruby is a Windows x64 one.
  # [clang] Whether CLANG is on PATH.
  # [target_libdir] The folder of the standard library for the target the
  #   build compiles for, as <tt>rustc --print target-libdir</tt> prints it,
  #   or +nil+ where rustc has none for it.
  def initialize(rustc_version:, windows_x64:, clang:, target_libdir:)
    @rustc_version = rustc_version
    @windows_x64 = windows_x64
    @clang = clang
    @target_libdir = target_libdir
  end

  # The toolchain of this machine, asking +rustc+ (the rustc Cargo runs)
  # and searching +path+.
  def self.of(rustc: ENV.fetch("RUSTC", "rustc"), windows_x64: windows_x64?, path: ENV.fetch("PATH", ""))
    target = windows_x64 ? ["--target", WINDOWS_X64] : []
    libdir = ask(rustc, "--print", "target-libdir", *target)
    libdir = nil unless libdir && File.directory?(libdir)
    clang = "#{CLANG}#{'.exe' if windows_x64}"
    found = path.split(File::PATH_SEPARATOR).any? { |dir| File.file?(File.join(dir, clang)) }
    new(rustc_version: ask(rustc, "-V"), windows_x64:, clang: found, target_libdir: libdir)
  end

  # Whether the Ruby running this is a Windows x64 one: RubyInstaller's and
  # the Ruby 4.1 Ferro builds both name their platform x64-mingw-ucrt, and
  # their processor x64.
  def self.windows_x64?(arch = RbConfig::CONFIG["arch"])
    arch.start_with?("x64-mingw")
  end

  # What a command prints, stripped, or +nil+ where it fails or is absent.
  def self.ask(*command)
    output, status = Open3.capture2(*command)
    output.strip if status.success?
  rescue SystemCallError
    nil
  end
  private_class_method :ask

  # The target Cargo builds for: WINDOWS_X64 on Windows x64, and +nil+,
  # the host's, elsewhere.
  def target
    WINDOWS_X64 if @windows_x64
  end

  # The folder that holds the standard library this build links.
  attr_reader :target_libdir

  # Raises Refused unless this machine builds the gem as every other Ferro
  # gem expects: with rustc RUST, or for a gem that links the runtime's
  # library, the very rustc +built_with+ names (Ferro::Runtime::RUSTC), and
  # on Windows x64, with Rust's gnullvm target and llvm-mingw's clang.
  def check!(built_with = nil)
    release = @rustc_version.to_s[/\Arustc (\S+)/, 1]
    unless release == RUST
      raise Refused, "ferro-runtime builds with rustc #{RUST}, the release every Ferro gem builds with, and " \
        "rustc -V prints #{@rustc_version.inspect}. Install it with: rustup toolchain install #{RUST}, " \
        "and build with RUSTUP_TOOLCHAIN=#{RUST}."
    end
    if built_with && @rustc_version != built_with
      raise Refused, "The installed ferro-runtime was built by #{built_with.inspect}, and rustc -V prints " \
        "#{@rustc_version.inspect}. A gem that links ferro-runtime's library builds with the rustc that built it."
    end
    return unless @windows_x64

    unless @target_libdir
      raise Refused, "ferro-runtime builds for #{WINDOWS_X64} on Windows x64, and rustc #{RUST} has no standard " \
        "library for it. Install it with: rustup target add #{WINDOWS_X64} --toolchain #{RUST}"
    end
    return if @clang

    raise Refused, "ferro-runtime links with #{CLANG} on Windows x64, and none is on PATH. Install llvm-mingw " \
      "#{LLVM_MINGW} (https://github.com/mstorsjo/llvm-mingw/releases/tag/#{LLVM_MINGW}), its ucrt-x86_64 " \
      "build, and put its bin folder on PATH. Or install the precompiled gem, which needs neither."
  end
end
