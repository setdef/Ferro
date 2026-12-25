# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "open3"
require "rbconfig"

# The Rust toolchain extconf.rb builds ferro-std with, and what it checks
# before Cargo runs: the one rustc release every Ferro gem builds with
# (docs/contributors/adr/008.md), whose shared library of std the gem
# carries, and on Windows x64, Rust's gnullvm target and the clang that
# links for it (gems/std/docs/contributors/design.md). Each fact about the
# machine comes in as a value, so a test gives it any machine's.
class FerroStdToolchain
  # Raised when this machine can't build the gem; the message says what
  # to install.
  class Refused < StandardError; end

  # The rustc release every Ferro gem builds with: mise.toml's pin, which
  # the gem's tests hold this to. std's version is rustc's, so the
  # gemspec's std_version is this too.
  RUST = "1.100.1"

  # The llvm-mingw release mise.toml pins for Windows x64, whose clang
  # links for WINDOWS_X64.
  LLVM_MINGW = "20261202"

  # Rust's target for Windows x64. The shared library of std for Rust's
  # other MinGW target, x86_64-pc-windows-gnu, imports GCC's runtime DLL,
  # libgcc_s_seh-1.dll, and msvcrt.dll, where Ruby uses the UCRT.
  WINDOWS_X64 = "x86_64-pc-windows-gnullvm"

  # The linker Rust's gnullvm target runs, which llvm-mingw provides.
  CLANG = "x86_64-w64-mingw32-clang"

  # The file name of std's shared library: libstd-<hash>.so on Linux,
  # libstd-<hash>.dylib on macOS, and std-<hash>.dll on Windows, where the
  # hash stands for the rustc build and the target.
  STD = /\A(?:lib)?std-\h+\.(?:so|dylib|dll)\z/

  # [rustc_version] What <tt>rustc -V</tt> prints, or +nil+ where rustc
  #   doesn't run.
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
  # Outfit's build of Ruby 4.1 both name their platform x64-mingw-ucrt.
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
  # rustc's host, elsewhere.
  def target
    WINDOWS_X64 if @windows_x64
  end

  # The arguments rustc links the extension with, after rb_sys's own:
  # std as a shared library, and on Windows x64, CLANG as the linker. The
  # last <tt>-C linker</tt> rustc is given is the one it runs, so CLANG
  # takes the place of the GCC rb_sys names, which can't link for
  # WINDOWS_X64, and takes the GCC arguments rb_sys gives with it.
  def rustc_args
    linker = @windows_x64 ? ["-C", "linker=#{CLANG}"] : []
    ["-C", "prefer-dynamic", *linker]
  end

  # The path of std's shared library, which the gem carries beside the
  # extension, or +nil+ where the target's folder has none.
  def std
    return unless @target_libdir

    # A Windows folder comes with backslashes, which a glob pattern reads
    # as escapes, so the folder is the listing's base, not its pattern.
    name = Dir.children(@target_libdir).sort.find { |file| file.match?(STD) }
    File.join(@target_libdir, name) if name
  end

  # Raises Refused unless this machine builds the gem as every other Ferro
  # gem expects: with rustc RUST, with a shared library of std for the
  # target, and on Windows x64, with llvm-mingw's clang.
  def check!
    release = @rustc_version.to_s[/\Arustc (\S+)/, 1]
    unless release == RUST
      raise Refused, "ferro-std builds with rustc #{RUST}, the release every Ferro gem builds with, and " \
        "rustc -V prints #{@rustc_version.inspect}. Install it with: rustup toolchain install #{RUST}, " \
        "and build with RUSTUP_TOOLCHAIN=#{RUST}."
    end
    check_std!
    return unless @windows_x64 && !@clang

    raise Refused, "ferro-std links with #{CLANG} on Windows x64, and none is on PATH. Install llvm-mingw " \
      "#{LLVM_MINGW} (https://github.com/mstorsjo/llvm-mingw/releases/tag/#{LLVM_MINGW}), its ucrt-x86_64 " \
      "build, and put its bin folder on PATH. Or install the precompiled gem, which needs neither."
  end

  private def check_std!
    return if std

    if @windows_x64
      raise Refused, "ferro-std builds for #{WINDOWS_X64} on Windows x64, and rustc #{RUST} has no standard " \
        "library for it. Install it with: rustup target add #{WINDOWS_X64} --toolchain #{RUST}"
    end
    raise Refused, "rustc #{RUST} has no shared library of std in #{@target_libdir.inspect}, which ferro-std carries"
  end
end
