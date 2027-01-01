# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "open3"
require "rbconfig"
require "rb_sys/mkmf"
require "shellwords"
require "tmpdir"
require_relative "triple"
require_relative "unwinder"

# The Rust toolchain extconf.rb builds ferro-std with, and what it checks
# before Cargo runs: the one rustc release every Ferro gem builds with
# (docs/contributors/adr/008.md), whose shared library of std the gem
# carries, and on Windows x64, Rust's gnullvm target and the clang that
# links for it, and on Linux, the LLD that links the extension
# (gems/std/docs/contributors/design.md). Each fact about the machine comes
# in as a value, so a test gives it any machine's. The build compiles for the
# target that Cargo or rb_sys was given, where it was given one, and else for
# rustc's host.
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

  # What the toolchain says of std's licenses, in its documentation.
  NOTICES = %w[COPYRIGHT-library.html licenses/LLVM-exception.txt licenses/Unicode-3.0.txt].freeze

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
  # [musl] Whether the build is for Linux with musl, as Alpine's is.
  # [bindgen_clang] Whether a <tt>clang</tt> is on PATH, which bindgen asks
  #   for the folders of the C headers.
  # [libclang] Whether there is a libclang for bindgen to load.
  # [given_target] The target Cargo or rb_sys was given, or +nil+.
  # [host] rustc's host, or +nil+ where rustc doesn't run.
  # [host_libdir] The folder of the standard library of rustc's host.
  # [cc] The C compiler rustc links with, as a command line.
  # [cc_machine] Answers the machine that +cc+ says it compiles for, or
  #   +nil+ where it doesn't say.
  # [unwinder] The FerroStdUnwinder that the gems link with, or +nil+ for
  #   the system's.
  def initialize(rustc_version:, windows_x64:, clang:, target_libdir:, linux: false, lld_on_path: false,
    cc_links: -> (_flags) { true }, musl: false, bindgen_clang: false, libclang: false, given_target: nil, host: nil,
    host_libdir: target_libdir, cc: "cc", cc_machine: -> {}, unwinder: nil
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
    @given_target = given_target
    @host = host
    @host_libdir = host_libdir
    @cc = cc
    @cc_machine = cc_machine
    @unwinder = unwinder
  end

  # The toolchain of this machine, asking +rustc+ (the rustc Cargo runs),
  # searching +path+, trying +cc+ (the C compiler rb_sys names as the
  # linker), and looking for libclang where +env+ or musl's systems keep it.
  # +given_target+ is the target rb_sys compiles for, from the variables and
  # Cargo's configuration that it reads. What the build is for, Linux or musl,
  # follows from that target where it isn't rustc's host, and else from
  # +host_os+. +unwinders+ answers the unwinder of a folder of libraries, for
  # musl.
  def self.of(rustc: ENV.fetch("RUSTC", "rustc"), windows_x64: windows_x64?, path: ENV.fetch("PATH", ""),
    host_os: RbConfig::CONFIG["host_os"], cc: RbConfig::MAKEFILE_CONFIG["CC"], env: ENV,
    given_target: rb_sys_target, unwinders: FerroStdUnwinder
  )
    given_target = nil if given_target.to_s.empty?
    host = host_of(rustc)
    system = (given_target && given_target != host) ? given_target : host_os
    target = windows_x64 ? WINDOWS_X64 : given_target
    libdir = libdir_of(rustc, target)
    musl = system.include?("musl")
    new(rustc_version: ask(rustc, "-V"), windows_x64:, clang: clang_on?(path), target_libdir: libdir,
      linux: system.include?("linux"), lld_on_path: on_path?("ld.lld", path), cc_links: -> (flags) { links?(cc, flags) },
      musl:, bindgen_clang: on_path?("clang", path), libclang: libclang?(env),
      given_target:, host:, host_libdir: target ? libdir_of(rustc, nil) : libdir, cc:, cc_machine: -> { machine_of(cc) },
      unwinder: (unwinders.of(libdir, cc) if musl))
  end

  # The target rb_sys compiles for, from the configuration that
  # create_rust_makefile, what rb_sys documents for an extconf.rb, yields to
  # its block. The block is left with throw, so rb_sys writes no Makefile.
  def self.rb_sys_target
    catch(:target) { create_rust_makefile("ferro_std_target") { |config| throw :target, config.target } }
  end
  private_class_method :rb_sys_target

  # rustc's host, the machine it runs on, or +nil+ where +rustc+ doesn't run.
  def self.host_of(rustc)
    ask(rustc, "-vV").to_s[/^host: (\S+)/, 1]
  end

  # The folder of the standard library of +target+, or of the host's without
  # one, or +nil+ where +rustc+ has none for it.
  def self.libdir_of(rustc, target)
    libdir = ask(rustc, "--print", "target-libdir", *(["--target", target] if target))
    libdir if libdir && File.directory?(libdir)
  end
  private_class_method :libdir_of

  # Whether llvm-mingw's clang is on +path+, by its name on Windows or on the
  # other systems.
  def self.clang_on?(path)
    on_path?("#{CLANG}.exe", path) || on_path?(CLANG, path)
  end
  private_class_method :clang_on?

  # The machine +cc+ compiles for, as it prints it. musl-gcc is a GCC for
  # glibc that links with musl, and prints glibc's.
  def self.machine_of(cc)
    machine = ask(*cc.shellsplit, "-dumpmachine", err: File::NULL)
    cc.include?("musl-gcc") ? machine&.sub("gnu", "musl") : machine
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

  # The FerroStdUnwinder that the gems link with, which ferro-std carries for
  # Linux with musl, or +nil+.
  attr_reader :unwinder

  # The target Cargo builds for: WINDOWS_X64 for a Windows x64 Ruby, unless
  # the target given is another system's, and else the target given, or +nil+,
  # rustc's host.
  def target
    return WINDOWS_X64 if @windows_x64 && (@given_target.nil? || @given_target.include?("windows"))

    @given_target
  end

  # The linker rustc runs in place of the C compiler Ruby was built with:
  # CLANG on Windows x64, whose target that compiler can't link for, and
  # +nil+, Ruby's own, elsewhere.
  def linker
    CLANG if target == WINDOWS_X64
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
  # rustflags holds too. For musl, rustc links the C library into what it
  # builds unless told not to, and Cargo then refuses to build a shared
  # library. Every crate links with the unwinder too, in place of a static copy
  # of GCC's that a tool may have given the linker. Compiling on musl,
  # <tt>--cfg ferro_system_lld</tt> tells the build scripts of the shared
  # libraries, which see it as CARGO_CFG_FERRO_SYSTEM_LLD, to link with the LLD
  # on PATH, as rustc_args does for the extension.
  def target_flags
    return [] unless @musl

    ["-C", "target-feature=-crt-static", *@unwinder&.rustflags, *(["--cfg", "ferro_system_lld"] if on_musl?)]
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

  # The toolchain's notices for std, and the texts of the licenses they list
  # beyond Rust's own, each that the toolchain has.
  def notices
    return [] unless @target_libdir

    doc = File.expand_path("../../../../share/doc/rust", @target_libdir)
    NOTICES.map { |name| File.join(doc, name) }.select { |file| File.file?(file) }
  end

  # Raises Refused unless this machine builds the gem as every other Ferro
  # gem expects: with rustc RUST, with a shared library of std for the
  # target, for a Windows x64 Ruby, with llvm-mingw's clang, for Linux from
  # another machine, with a C compiler for it, and on musl, with
  # MUSL_PACKAGES.
  def check!
    release = @rustc_version.to_s[/\Arustc (\S+)/, 1]
    unless release == RUST
      raise Refused, "ferro-std builds with rustc #{RUST}, the release every Ferro gem builds with, and " \
        "rustc -V prints #{@rustc_version.inspect}. Install it with: rustup toolchain install #{RUST}, " \
        "and build with RUSTUP_TOOLCHAIN=#{RUST}."
    end
    check_std!
    check_cc!
    check_musl!
    return unless target == WINDOWS_X64 && !@clang

    raise Refused, "ferro-std links with #{CLANG} on Windows x64, and none is on PATH. Install llvm-mingw " \
      "#{LLVM_MINGW} (https://github.com/mstorsjo/llvm-mingw/releases/tag/#{LLVM_MINGW}), its ucrt-x86_64 " \
      "build, and put its bin folder on PATH. Or install the precompiled gem, which needs neither."
  end

  # Whether the build is for a target other than rustc's host.
  private def cross?
    !@given_target.nil? && @given_target != @host
  end

  # Whether the build is for musl on musl, where the C runtime's objects that
  # every link reads are the compiling machine's.
  private def on_musl?
    @musl && !cross?
  end

  # The C compiler's arguments that have it link with LLD: the toolchain's
  # own, or else the one on PATH, which on musl it always is. None for a
  # system other than Linux, where the machine has neither, or where the
  # compiler can't use it, as GCC before 9 can't.
  private def lld_flags
    return [] unless @linux

    folder = gcc_ld
    return [] unless folder || @lld_on_path

    flags = ["-fuse-ld=lld", *("-B#{folder}" if folder)]
    @cc_links.call(flags) ? flags : []
  end

  # The folder of the toolchain's <tt>ld.lld</tt>, beside the host's
  # libraries, since it runs on the host whatever it links for, or +nil+ where
  # the toolchain has none, as a distribution's may not. Not on musl, where
  # rustc's LLD is built without zlib and can't read the compressed debugging
  # sections of Alpine's C objects.
  private def gcc_ld
    return unless @host_libdir && !on_musl?

    folder = File.join(File.dirname(@host_libdir), "bin", "gcc-ld")
    folder if File.file?(File.join(folder, "ld.lld"))
  end

  private def check_std!
    return if std

    if target == WINDOWS_X64
      raise Refused, "ferro-std builds for #{WINDOWS_X64} on Windows x64, and rustc #{RUST} has no standard " \
        "library for it. Install it with: rustup target add #{WINDOWS_X64} --toolchain #{RUST}"
    end
    if cross?
      raise Refused, "ferro-std is to compile for #{target}, and rustc #{RUST} has no shared library of std for it. " \
        "Install it with: rustup target add #{target} --toolchain #{RUST}"
    end
    raise Refused, "rustc #{RUST} has no shared library of std in #{@target_libdir.inspect}, which ferro-std carries" \
      "#{". Alpine's rust package has none: run #{MUSL_PACKAGES}, then rustup-init, and rustup toolchain install #{RUST}" if @musl}"
  end

  # A C compiler for another Linux links a shared library without an error,
  # and the gem would not load.
  private def check_cc!
    return unless cross? && @linux

    machine = @cc_machine.call
    return if machine && FerroStdTriple.new(target).built_by?(FerroStdTriple.new(machine))

    raise Refused, "ferro-std is to compile for #{target}, and the C compiler of this Ruby's configuration, " \
      "#{@cc}, #{machine ? "compiles for #{machine}" : "doesn't say what it compiles for"}. " \
      "Install a C compiler for #{target}, and compile with the rbconfig.rb of a Ruby for it, whose CC is that compiler."
  end

  private def check_musl!
    return unless on_musl?

    missing = { "ld.lld" => @lld_on_path, "clang" => @bindgen_clang, "libclang" => @libclang }.reject { |_, found| found }
    return if missing.empty?

    raise Refused, "On Linux with musl, as on Alpine, the Ferro gems build with LLD and libclang, and this system " \
      "lacks #{missing.keys.join(', ')}. Install what the build needs with: #{MUSL_PACKAGES}"
  end
end
