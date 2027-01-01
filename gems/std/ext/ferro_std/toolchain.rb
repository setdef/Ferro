# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "open3"
require "rbconfig"
require "shellwords"
require "tmpdir"

# The Rust toolchain extconf.rb builds ferro-std with, and what it checks
# before Cargo runs: the one rustc release every Ferro gem builds with
# (docs/contributors/adr/008.md), whose shared library of std the gem
# carries, and on Windows x64, Rust's gnullvm target and the clang that
# links for it, and on Linux, the LLD that links the extension
# (gems/std/docs/contributors/design.md). Each fact about the machine comes
# in as a value, so a test gives it any machine's.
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

  # What a build on musl is missing, installed with Alpine's packages: LLD,
  # in place of the toolchain's, clang and libclang for bindgen, and rustup
  # for a rustc with std as a shared library.
  MUSL_PACKAGES = "apk add build-base clang-dev lld rustup"

  # Where Alpine and other musl systems install libclang.
  LIBCLANG = ["/usr/lib/libclang.so*", "/usr/lib/llvm*/lib/libclang.so*"].freeze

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
  # [linux] Whether the Ruby is a Linux one.
  # [lld_on_path] Whether an <tt>ld.lld</tt> is on PATH.
  # [cc_links] Answers whether the C compiler rustc links with links a
  #   shared library with the arguments it is given.
  # [musl] Whether the Ruby is a Linux one with musl, as Alpine's is.
  # [bindgen_clang] Whether a <tt>clang</tt> is on PATH, which bindgen asks
  #   for the folders of the C headers.
  # [libclang] Whether there is a libclang for bindgen to load.
  def initialize(rustc_version:, windows_x64:, clang:, target_libdir:, linux: false, lld_on_path: false,
    cc_links: -> (_flags) { true }, musl: false, bindgen_clang: false, libclang: false
  )
    @rustc_version = rustc_version
    @windows_x64 = windows_x64
    @clang = clang
    @target_libdir = target_libdir
    @linux = linux
    @lld_on_path = lld_on_path
    @cc_links = cc_links
    @musl = musl
    @bindgen_clang = bindgen_clang
    @libclang = libclang
  end

  # The toolchain of this machine, asking +rustc+ (the rustc Cargo runs),
  # searching +path+, trying +cc+ (the C compiler rb_sys names as the
  # linker), and looking for libclang where +env+ or musl's systems keep it.
  def self.of(rustc: ENV.fetch("RUSTC", "rustc"), windows_x64: windows_x64?, path: ENV.fetch("PATH", ""),
    host_os: RbConfig::CONFIG["host_os"], cc: RbConfig::MAKEFILE_CONFIG["CC"], env: ENV
  )
    target = windows_x64 ? ["--target", WINDOWS_X64] : []
    libdir = ask(rustc, "--print", "target-libdir", *target)
    libdir = nil unless libdir && File.directory?(libdir)
    clang = "#{CLANG}#{'.exe' if windows_x64}"
    new(rustc_version: ask(rustc, "-V"), windows_x64:, clang: on_path?(clang, path), target_libdir: libdir,
      linux: host_os.include?("linux"), lld_on_path: on_path?("ld.lld", path), cc_links: -> (flags) { links?(cc, flags) },
      musl: host_os.include?("musl"), bindgen_clang: on_path?("clang", path), libclang: libclang?(env))
  end

  # Whether LIBCLANG_PATH names a libclang, or a folder Alpine or another
  # musl system installs one in has it.
  def self.libclang?(env)
    env.key?("LIBCLANG_PATH") || !Dir.glob(LIBCLANG).empty?
  end
  private_class_method :libclang?

  # Whether a folder of +path+ holds +program+.
  def self.on_path?(program, path)
    path.split(File::PATH_SEPARATOR).any? { |dir| File.file?(File.join(dir, program)) }
  end
  private_class_method :on_path?

  # Whether +cc+, a command line, links an empty shared library with +flags+.
  def self.links?(cc, flags)
    Dir.mktmpdir("ferro-std-link") do |dir|
      output = File.join(dir, "empty.so")
      !ask(*cc.shellsplit, *flags, "-shared", "-nostdlib", "-o", output, "-x", "c", File::NULL, err: File::NULL).nil?
    end
  end
  private_class_method :links?

  # Whether the Ruby running this is a Windows x64 one: RubyInstaller's and
  # Outfit's build of Ruby 4.1 both name their platform x64-mingw-ucrt.
  def self.windows_x64?(arch = RbConfig::CONFIG["arch"])
    arch.start_with?("x64-mingw")
  end

  # What a command prints, stripped, or +nil+ where it fails or is absent.
  def self.ask(*command, **)
    output, status = Open3.capture2(*command, **)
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

  # The linker rustc runs in place of the C compiler Ruby was built with:
  # CLANG on Windows x64, whose target that compiler can't link for, and
  # +nil+, Ruby's own, elsewhere.
  def linker
    CLANG if @windows_x64
  end

  # The arguments rustc links the extension with, after rb_sys's own:
  # std as a shared library, on Windows x64, CLANG as the linker, and on
  # Linux, LLD where there is one, so that the extension records each shared
  # library it imports from. The last <tt>-C linker</tt> rustc is given is
  # the one it runs, so CLANG takes the place of the GCC rb_sys names, which
  # can't link for WINDOWS_X64, and takes the GCC arguments rb_sys gives
  # with it.
  def rustc_args
    ["-C", "prefer-dynamic", *(["-C", "linker=#{linker}"] if linker), *lld_flags.flat_map { |flag| ["-C", "link-arg=#{flag}"] }]
  end

  # The flags Cargo gives every crate of a build on a shared library of
  # std, build scripts among them, where rustc_args reach the extension
  # alone: without <tt>prefer-dynamic</tt> a Rust +dylib+ links std's
  # rlibs, and the extension that links it fails to build.
  def rustflags
    ["-C", "prefer-dynamic", *target_flags]
  end

  # The flags the system needs Cargo to give every crate of any gem, which
  # rustflags holds too. On musl, rustc links the C library into what it
  # builds unless told not to, and Cargo then refuses to build a shared
  # library. <tt>--cfg ferro_system_lld</tt> tells the build scripts of the
  # shared libraries, which see it as CARGO_CFG_FERRO_SYSTEM_LLD, to link
  # with the LLD on PATH, as rustc_args does for the extension.
  def target_flags
    return [] unless @musl

    ["-C", "target-feature=-crt-static", "--cfg", "ferro_system_lld"]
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
  # target, on Windows x64, with llvm-mingw's clang, and on musl, with
  # MUSL_PACKAGES.
  def check!
    release = @rustc_version.to_s[/\Arustc (\S+)/, 1]
    unless release == RUST
      raise Refused, "ferro-std builds with rustc #{RUST}, the release every Ferro gem builds with, and " \
        "rustc -V prints #{@rustc_version.inspect}. Install it with: rustup toolchain install #{RUST}, " \
        "and build with RUSTUP_TOOLCHAIN=#{RUST}."
    end
    check_std!
    check_musl!
    return unless @windows_x64 && !@clang

    raise Refused, "ferro-std links with #{CLANG} on Windows x64, and none is on PATH. Install llvm-mingw " \
      "#{LLVM_MINGW} (https://github.com/mstorsjo/llvm-mingw/releases/tag/#{LLVM_MINGW}), its ucrt-x86_64 " \
      "build, and put its bin folder on PATH. Or install the precompiled gem, which needs neither."
  end

  # The C compiler's arguments that have it link with LLD: the toolchain's
  # own, or else the one on PATH, which on musl it always is. None off
  # Linux, where the machine has neither, or where the compiler can't use
  # it, as GCC before 9 can't.
  private def lld_flags
    return [] unless @linux

    folder = gcc_ld
    return [] unless folder || @lld_on_path

    flags = ["-fuse-ld=lld", *("-B#{folder}" if folder)]
    @cc_links.call(flags) ? flags : []
  end

  # The folder of the toolchain's <tt>ld.lld</tt>, beside the target's
  # libraries, or +nil+ where it has none, as a distribution's may not.
  # Not on musl, where rustc's LLD is built without zlib and can't read the
  # compressed debugging sections of Alpine's C objects.
  private def gcc_ld
    return unless @target_libdir && !@musl

    folder = File.join(File.dirname(@target_libdir), "bin", "gcc-ld")
    folder if File.file?(File.join(folder, "ld.lld"))
  end

  private def check_std!
    return if std

    if @windows_x64
      raise Refused, "ferro-std builds for #{WINDOWS_X64} on Windows x64, and rustc #{RUST} has no standard " \
        "library for it. Install it with: rustup target add #{WINDOWS_X64} --toolchain #{RUST}"
    end
    raise Refused, "rustc #{RUST} has no shared library of std in #{@target_libdir.inspect}, which ferro-std carries" \
      "#{". Alpine's rust package has none: run #{MUSL_PACKAGES}, then rustup-init, and rustup toolchain install #{RUST}" if @musl}"
  end

  private def check_musl!
    return unless @musl

    missing = { "ld.lld" => @lld_on_path, "clang" => @bindgen_clang, "libclang" => @libclang }.reject { |_, found| found }
    return if missing.empty?

    raise Refused, "On Linux with musl, as on Alpine, the Ferro gems build with LLD and libclang, and this system " \
      "lacks #{missing.keys.join(', ')}. Install what the build needs with: #{MUSL_PACKAGES}"
  end
end
