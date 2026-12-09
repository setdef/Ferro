# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "etc"
require "fileutils"
require "openssl"
require "rbconfig"
require "timeout"
require "yaml"
require_relative "precompiled_rubies"

# Ruby 4.1 for Windows, built from the files tasks/windows_ruby.yml pins,
# the ones Fledge builds its Windows runtimes' Ruby from
# (docs/contributors/design/setup.md, "Ruby 4.1 on Windows"):
#
#   mise x -- ruby tasks/windows_ruby.rb build
#
# builds it into the folder FERRO_WINDOWS_RUBY names, which mise.toml
# sets, unless a build there finished, and prints the folder. It runs on
# Windows, on mise.toml's Ruby 4.0, before the bundle exists, so it needs
# only Ruby's standard library, and it takes the bash, zstd, tar, and gpgv
# that unpack and check MSYS2's files from the MSYS2 mise.toml pins
# (MSYS2_PATH).
#
# The build unpacks an MSYS2 of its own from the pinned base system and
# packages, each checked against its SHA-256 and its signature, builds
# zlib, libyaml, libffi, and OpenSSL as static libraries in it, and then
# Ruby, as Fledge's RuntimeBuilder::WindowsRuby builds it: Ruby's DLL,
# with its extensions linking those libraries statically, so that it runs
# with Windows' own DLLs alone. It leaves out what only an app Fledge
# packages needs: its edits of Ruby's source but the one TLS needs, its
# own ruby.exe, its CA bundle, and its pruning. That MSYS2 builds Ruby
# alone, and goes with the build's other files; the gems compile with the
# MSYS2 mise.toml pins, as Fledge's developers' gems compile with theirs.
#
# The Ruby carries no CA bundle. The gems the gate tests make no HTTPS
# request, and the ABI a precompiled gem loads against does not depend on
# one, so a bundle would add a license (curl.se's bundle is MPL-2.0, and
# Fledge's way of pointing OpenSSL at it is BSD-2-Clause code) for nothing
# the gate proves. RubyGems bundles certificates for rubygems.org alone,
# so a download from any other host fails with "certificate verify
# failed", and a step that downloads runs on mise.toml's Ruby 4.0.
#
# Ferro's own code, which follows Fledge's tasks/runtime_builder/msys2.rb,
# ruby_build.rb, and windows_ruby.rb at 53225de3 (setdef/Fledge); the
# parts adapted from them are marked.
class WindowsRuby
  # Why the build stopped.
  class Failure < StandardError; end

  # The pins.
  PINS = File.join(__dir__, "windows_ruby.yml")

  # The file in the Ruby's folder that says its build finished.
  DONE = ".ferro-windows-ruby"

  # For each Windows platform: the MSYS2 environment that builds its Ruby,
  # as MSYSTEM names it, the folder its packages install into, its target
  # triplet, and OpenSSL's Configure target.
  ENVIRONMENTS = {
    "x64-mingw-ucrt" => %w[UCRT64 ucrt64 x86_64-w64-mingw32 mingw64],
    "aarch64-mingw-ucrt" => %w[CLANGARM64 clangarm64 aarch64-w64-mingw32 mingwarm64],
  }.freeze

  # The libraries built with configure, in the order they build.
  AUTOTOOLS = %w[zlib libyaml libffi].freeze

  # What the built Ruby must load and do: the extensions RubyGems and
  # Bundler need, and a TLS connection over the loopback interface, which
  # fails where OpenSSL's socket calls reach Ruby's own functions of the
  # same names (#edit_openssl_extconf).
  CHECK = <<~'RUBY'
    require "zlib"
    require "psych"
    require "fiddle"
    require "openssl"
    require "socket"
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=localhost")
    cert.public_key = key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    cert.sign(key, OpenSSL::Digest.new("SHA256"))
    server = TCPServer.new("127.0.0.1", 0)
    context = OpenSSL::SSL::SSLContext.new
    context.cert = cert
    context.key = key
    accepted = Thread.new { OpenSSL::SSL::SSLSocket.new(server.accept, context).tap(&:accept).then { |tls| tls.puts(tls.gets) } }
    client = OpenSSL::SSL::SSLSocket.new(TCPSocket.new("127.0.0.1", server.addr[1]))
    client.connect
    client.puts("tls")
    answer = client.gets
    raise "TLS over the loopback interface answered #{answer.inspect}" unless answer == "tls\n"

    accepted.join(10)
    print RUBY_DESCRIPTION, "\n", RbConfig::CONFIG["ruby_version"]
  RUBY

  # Runs a build's commands for real, from argument lists.
  class Runner
    # Runs +argv+ in +chdir+ with +env+ added, its output written to the
    # file +log+, and answers whether it succeeded.
    def run(env, argv, chdir:, log:)
      system(env, *argv, chdir:, out: log, err: [:child, :out], exception: false) == true
    end
  end

  attr_reader :prefix

  # +prefix+ is where the Ruby goes; +platform+ is the Windows platform it
  # is for, as RubyGems names it; +tools+ is the usr/bin folder of the MSYS2
  # whose bash, zstd, tar, and gpgv unpack and check MSYS2's files; +pins+
  # is what PINS holds; +runner+ runs each command (a Runner, or whatever
  # answers #run); +fetch+ downloads a file and checks it, as
  # PrecompiledRubies.download does; and +out+ is where the build says
  # what it does.
  def initialize(prefix:, platform:, tools:, pins: YAML.safe_load_file(PINS), runner: Runner.new,
    fetch: PrecompiledRubies.method(:download), out: $stdout
  )
    @prefix = prefix.tr("\\", "/")
    raise Failure, "the Ruby's folder must be an absolute path, not #{prefix.inspect}" unless File.absolute_path?(@prefix) && File.dirname(@prefix) != @prefix
    @platform = platform.to_s
    @msystem, @folder, @chost, @openssl_target = ENVIRONMENTS.fetch(@platform) do
      raise Failure, "Ruby 4.1 is built for #{ENVIRONMENTS.keys.join(' and ')}, not #{@platform}"
    end
    @tools = tools.tr("\\", "/")
    @pins = pins
    @runner = runner
    @fetch = fetch
    @out = out
  end

  # Whether a build into #prefix finished.
  def built?
    File.file?(File.join(@prefix, DONE))
  end

  # Builds the Ruby into #prefix, unless a build there finished, and
  # returns #prefix. One build of a folder runs at a time, under a lock
  # beside it; one that waited finds the Ruby the other built.
  def build
    return @prefix if built?

    FileUtils.mkdir_p(File.dirname(@prefix))
    File.open("#{@prefix}.lock", File::RDWR | File::CREAT, 0o644) do |lock|
      lock.flock(File::LOCK_EX)
      build_unlocked unless built?
    end
    @prefix
  end

  # The path MSYS2's programs give the Windows path +windows+: /c/x for
  # C:/x or C:\x.
  def self.msys_path(windows)
    windows.tr("\\", "/").sub(%r{\A([A-Za-z]):(?=/|\z)}) { "/#{Regexp.last_match(1).downcase}" }
  end

  # The text of Ruby's ext/openssl/extconf.rb +text+, with Winsock's
  # library named among the extension's own, which mkmf puts before Ruby's.
  # Ruby's DLL exports send, recv, and Winsock's other socket functions
  # under their own names as its rb_w32_ functions, which take a file
  # descriptor, and OpenSSL, linked into openssl.so, calls them with a
  # socket. LLD, CLANGARM64's linker, binds each name to the first library
  # on the command line, so on ARM64 every TLS connection failed with
  # ENOTSOCK; GNU ld, UCRT64's, binds the same either way. Fledge's
  # RuntimeBuilder::RubySource.openssl_extconf_winsock, whose comment cites
  # Ruby's sources.
  def self.edit_openssl_extconf(text)
    edited = text.sub(/^create_makefile\("openssl"\)$/) { "$LOCAL_LIBS = \"-lws2_32 \#{$LOCAL_LIBS}\"\ncreate_makefile(\"openssl\")" }
    raise Failure, "ext/openssl/extconf.rb no longer makes its Makefile with create_makefile(\"openssl\")" if edited == text

    edited
  end

  # The text of rbconfig.rb +text+ without the --with-*-dir options that
  # name +deps+, the libraries' folder, which the build deletes. mkmf reads
  # configure_args back for every extension's dir_config, so a gem that
  # called dir_config("openssl") would look in it. Raises when another such
  # option remains.
  def self.forget_libraries(text, deps)
    edited = text.gsub(/ ?'--with-[\w-]+-dir=#{Regexp.escape(deps)}'/, "")
    remaining = edited[/ ?'--with-[\w-]+-dir=[^']*'/]
    raise Failure, "rbconfig.rb still holds #{remaining.strip}, a folder of the build" if remaining

    edited
  end

  # The bytes of the ASCII-armored OpenPGP key block +armored+, which gpgv
  # reads only as binary (RFC 4880, section 6). Raises when the armor's
  # CRC-24 does not match its data.
  def self.dearmor(armored)
    body = armored[/^-----BEGIN PGP PUBLIC KEY BLOCK-----\r?\n(.*?)^-----END PGP PUBLIC KEY BLOCK-----/m, 1] or
      raise Failure, "no ASCII-armored OpenPGP public key block"
    lines = body.split(/\r?\n\r?\n/, 2).last.to_s.lines.map(&:strip).reject(&:empty?)
    checksum = lines.last.to_s.start_with?("=") ? lines.pop.to_s.delete_prefix("=") : nil
    bytes = lines.join.unpack1("m0")
    raise Failure, "the armor's CRC-24 does not match its data" if checksum && [crc24(bytes)].pack("N").byteslice(1, 3) != checksum.unpack1("m0")

    bytes
  end

  # The CRC-24 of OpenPGP's armor (RFC 4880, section 6.1).
  def self.crc24(bytes)
    bytes.each_byte.reduce(0xB704CE) do |crc, byte|
      crc ^= byte << 16
      8.times { crc = (crc << 1).then { |shifted| shifted.anybits?(0x1000000) ? shifted ^ 0x1864CFB : shifted } }
      crc
    end & 0xFFFFFF
  end

  # Whether gpgv's status lines +status+ say the signature is good, and,
  # where +fingerprint+ names one, made by that key.
  def self.validly_signed?(status, fingerprint = nil)
    key = fingerprint ? Regexp.escape(fingerprint) : "\\h{40}"
    status.match?(/^\[GNUPG:\] VALIDSIG \h{40} .* #{key}\r?$/)
  end

  private def build_unlocked
    work = "#{@prefix}.work"
    FileUtils.rm_rf([work, @prefix])
    FileUtils.mkdir_p(work)
    root = install_msys2(work)
    deps = File.join(work, "deps")
    AUTOTOOLS.each { |name| build_library(name, root, work, deps) }
    build_openssl(root, work, deps)
    build_ruby(root, work, deps)
    forget_libraries(deps)
    strip_debug(root, work)
    check
    File.write(File.join(@prefix, DONE), "#{@pins.fetch('ruby').fetch('url')}\n")
    FileUtils.rm_rf(work)
    @out.puts "Built Ruby in #{@prefix}"
  end

  # Unpacks the base system and the environment's packages into +work+,
  # after checking each file's signature, and returns the MSYS2's root.
  private def install_msys2(work)
    msys2 = @pins.fetch("msys2")
    base = msys2.fetch("base")
    key = base.fetch("signature").fetch("key")
    installer_keyring = keyring(File.read(fetched(key)), File.join(work, "msys2-installer.gpg"))
    archive = verified(base, installer_keyring, key.fetch("fingerprint"), work)
    unpack(archive, work, work, "msys2-base")
    root = File.join(work, "msys64")
    raise Failure, "#{File.basename(archive)} holds no msys64/usr/bin/bash.exe" unless File.file?(File.join(root, "usr", "bin", "bash.exe"))

    packagers = packager_keyring(msys2.fetch("keyring"), work)
    msys2.fetch("packages").fetch(@platform).each do |path, pin|
      unpack(verified(package(path, pin), packagers, nil, work), root, work, File.basename(path))
    end
    root
  end

  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2026 setdef <kerrick@setdef.com>
  # SPDX-SnippetComment: Adapted from Fledge's tasks/runtime_builder/msys2.rb at 53225de3 (setdef/Fledge), its REPOSITORY, MIRROR, and package.

  # Where MSYS2 publishes its packages and their signatures: a package
  # pin's path is relative to it. repo.msys2.org keeps every version;
  # mirror.msys2.org sends a download to a mirror near the computer, and
  # may have dropped an old version, so it is asked first and the
  # repository after it.
  REPOSITORY = "https://repo.msys2.org/"
  MIRROR = "https://mirror.msys2.org/"

  # The pin of the package at +path+ in MSYS2's repository, and of its
  # signature.
  private def package(path, pin)
    {
      "url" => MIRROR + path,
      "mirrors" => [REPOSITORY + path],
      "sha256" => pin.fetch("sha256"),
      "signature" => { "url" => "#{MIRROR}#{path}.sig", "mirrors" => ["#{REPOSITORY}#{path}.sig"], "sha256" => pin.fetch("signature") },
    }
  end
  # SPDX-SnippetEnd

  # The keys MSYS2 signs its packages with, from the pinned msys2-keyring
  # package, as pacman-key reads them.
  private def packager_keyring(pin, work)
    unpacked = File.join(work, "msys2-keyring")
    FileUtils.mkdir_p(unpacked)
    unpack(fetched(pin), unpacked, work, "msys2-keyring")
    keyring(File.read(File.join(unpacked, "usr", "share", "pacman", "keyrings", "msys2.gpg")), File.join(work, "msys2-packagers.gpg"))
  end

  # Writes the ASCII-armored key blocks of +armored+ as the binary keyring
  # +path+, which gpgv reads, and returns +path+.
  private def keyring(armored, path)
    blocks = armored.scan(/^-----BEGIN PGP PUBLIC KEY BLOCK-----.*?^-----END PGP PUBLIC KEY BLOCK-----/m)
    raise Failure, "#{File.basename(path)}: no public key block" if blocks.empty?

    File.binwrite(path, blocks.map { |block| self.class.dearmor(block) }.join)
    path
  end

  # Downloads the file +pin+ names, and its signature, and checks the
  # signature with gpgv against +keyring+ alone, and against the key
  # +fingerprint+ where it names one. Returns the file's path.
  private def verified(pin, keyring, fingerprint, work)
    file = fetched(pin)
    signature = fetched(pin.fetch("signature"))
    status = File.join(work, "logs", "gpgv-#{File.basename(file)}.log")
    in_tools("gpgv", "--keyring", self.class.msys_path(keyring), "--status-fd", "1", self.class.msys_path(signature),
      self.class.msys_path(file), log: status, chdir: work)
    raise Failure, "#{pin.fetch('url')} is not signed by #{fingerprint || 'a key of msys2-keyring'}" unless
      self.class.validly_signed?(File.read(status), fingerprint)

    file
  end

  # Unpacks the Zstandard-compressed tarball +archive+ into +into+, leaving
  # out the files pacman keeps about a package.
  private def unpack(archive, into, work, name)
    FileUtils.mkdir_p(into)
    script = 'set -o pipefail; zstd -dc --long=31 "$1" | tar -x -C "$2" --exclude=.PKGINFO --exclude=.BUILDINFO --exclude=.MTREE --exclude=.INSTALL'
    in_tools("bash", "-c", script, "bash", self.class.msys_path(archive), self.class.msys_path(into),
      log: File.join(work, "logs", "unpack-#{name}.log"), chdir: into)
  end

  # Runs the tools' program +argv+ with the tools' folder first on PATH.
  private def in_tools(*argv, log:, chdir:)
    path = [@tools, *ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)].join(File::PATH_SEPARATOR)
    logged({ "PATH" => path }, [File.join(@tools, "#{argv.first}.exe"), *argv.drop(1)], chdir:, log:)
  end

  # Downloads the file +pin+ names, from its url or else from each of its
  # mirrors, and returns its path once its SHA-256 is the pin's.
  private def fetched(pin)
    urls = [pin.fetch("url"), *pin.fetch("mirrors", [])]
    urls.each_with_index do |url, index|
      return @fetch.call(url, pin.fetch("sha256"), downloads, out: @out, pinned_in: "tasks/windows_ruby.yml")
    rescue PrecompiledRubies::Failure, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError => e
      raise Failure, e.message if index == urls.size - 1

      warn "#{url}: #{e.message}; trying #{urls[index + 1]}"
    end
  end

  # Where the downloads stay between builds, beside the Ruby's folder.
  private def downloads
    File.join(File.dirname(@prefix), "downloads")
  end

  # Unpacks the gzip tarball +pin+ names into a folder of +work+ named
  # +name+, in the MSYS2 at +root+, and returns the folder.
  private def source(pin, name, root, work)
    folder = File.join(work, "sources", name)
    FileUtils.mkdir_p(folder)
    in_msys2(root, "tar", "-xzf", self.class.msys_path(fetched(pin)), "-C", self.class.msys_path(folder), "--strip-components=1",
      "--no-same-owner", chdir: folder, log: File.join(work, "logs", "#{name}-unpack.log"))
    folder
  end

  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2026 setdef <kerrick@setdef.com>
  # SPDX-SnippetComment: Adapted from Fledge's tasks/runtime_builder/ruby_build.rb at 53225de3 (setdef/Fledge), its build_autotools, build_openssl, Shared, and configure_options, and from its windows_ruby.rb, tree.

  # Builds the library +name+ into +deps+ as a static library.
  private def build_library(name, root, work, deps)
    folder = source(@pins.fetch("libraries").fetch(name), name, root, work)
    options = (name == "zlib") ? ["--static"] : ["--disable-shared", "--enable-static", "--with-pic"]
    options += %w[--disable-docs --disable-multi-os-directory] if name == "libffi"
    step(root, work, "#{name}-configure", { "CFLAGS" => "-O2" }, "./configure", "--prefix=#{self.class.msys_path(deps)}",
      "--libdir=#{self.class.msys_path(File.join(deps, 'lib'))}", *options, chdir: folder)
    step(root, work, "#{name}-make", {}, "make", "-j#{Etc.nprocessors}", chdir: folder)
    step(root, work, "#{name}-install", {}, "make", "install", chdir: folder)
  end

  # OpenSSL's folders, where it reads its configuration file and looks for
  # certificates and modules, are compiled in. A MinGW build's Configure
  # takes them from the prefix, a folder any user of the computer could
  # make and fill with a configuration file every Ruby's OpenSSL loads
  # (CVE-2019-1552), so make sets them where OpenSSL's own Windows builds
  # keep them, which only an administrator can write to.
  OPENSSL_FOLDER = "C:/Program Files/Common Files/SSL"

  # Builds OpenSSL's libraries into +deps+, statically, with none of its
  # programs, tests, documents, or modules. ARM64's target, which OpenSSL
  # 3.5 lacks, is the pins' openssl_arm64_target, without assembly.
  private def build_openssl(root, work, deps)
    folder = source(@pins.fetch("libraries").fetch("openssl"), "openssl", root, work)
    target = []
    if @openssl_target == "mingwarm64"
      config = File.join(work, "mingwarm64.conf")
      File.write(config, @pins.fetch("openssl_arm64_target"))
      target = ["no-asm", "--config=#{self.class.msys_path(config)}"]
    end
    step(root, work, "openssl-configure", {}, "./Configure", @openssl_target, "no-shared", "no-tests", "no-apps", "no-docs", "no-module",
      *target, "--prefix=#{self.class.msys_path(deps)}", "--libdir=lib", chdir: folder)
    step(root, work, "openssl-make", {}, "make", "-j#{Etc.nprocessors}", "build_libs", "OPENSSLDIR=#{OPENSSL_FOLDER}",
      "ENGINESDIR=#{OPENSSL_FOLDER}/engines-3", "MODULESDIR=#{OPENSSL_FOLDER}/ossl-modules", chdir: folder)
    step(root, work, "openssl-install", {}, "make", "install_dev", chdir: folder)
  end

  # Builds Ruby into #prefix: Ruby's DLL, with what Ruby's configure takes
  # by default on MinGW, which builds a Ruby of its own to run the build
  # with. --without-git takes the bundled gems the tarball carries, which
  # its SHA-256 pins, where git would clone those gems/bundled_gems names
  # by commit. --target gives rbconfig.rb a host_alias that config.sub
  # accepts, which a gem that builds a library for Ruby's host reads. On
  # x64, GCC's helpers link statically; clang, ARM64's compiler, refuses
  # -static-libgcc, and links its own helpers statically anyway. configure
  # and the extensions' extconf.rb read the folders in Windows' form.
  # Ruby's configure refuses YJIT on MinGW, and Fledge pins no Rust for
  # ZJIT on Windows, so the Ruby has no JIT.
  private def build_ruby(root, work, deps)
    folder = source(@pins.fetch("ruby"), "ruby", root, work)
    extconf = File.join(folder, "ext", "openssl", "extconf.rb")
    File.write(extconf, self.class.edit_openssl_extconf(File.read(extconf)))
    env = { "PKG_CONFIG_PATH" => File.join(deps, "lib", "pkgconfig") }
    step(root, work, "ruby-configure", env, "./configure", *configure_options(deps), chdir: folder)
    step(root, work, "ruby-make", env, "make", "-j#{Etc.nprocessors}", chdir: folder)
    step(root, work, "ruby-install", env, "make", "install-nodoc", chdir: folder)
  end

  # The options of Ruby's configure.
  private def configure_options(deps)
    [
      "--without-git",
      "--prefix=#{@prefix}",
      "--enable-shared",
      "--without-baseruby",
      "--target=#{@chost}",
      "--disable-install-doc",
      "--disable-install-rdoc",
      *%w[openssl libyaml libffi zlib].map { |name| "--with-#{name}-dir=#{deps}" },
      "--without-gmp",
      *("LDFLAGS=-static-libgcc" if @platform == "x64-mingw-ucrt"),
    ]
  end
  # SPDX-SnippetEnd

  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2026 setdef <kerrick@setdef.com>
  # SPDX-SnippetComment: Adapted from Fledge's tasks/runtime_builder/windows_ruby.rb at 12f4c962 (setdef/Fledge), its forget_libraries.

  # Removes from the rbconfig.rb of the Ruby at #prefix the options whose
  # folder is +deps+, as Fledge's RuntimeBuilder::WindowsRuby#forget_libraries
  # does, and fails when another remains.
  private def forget_libraries(deps)
    Dir.glob(File.join(@prefix, "lib", "ruby", "*", "*", "rbconfig.rb")).each do |path|
      File.binwrite(path, self.class.forget_libraries(File.binread(path), deps))
    end
  end
  # SPDX-SnippetEnd

  # Strips the debug information Ruby's build compiles in from Ruby's DLL
  # and every extension, with the MSYS2's strip, as Fledge's
  # RuntimeBuilder::WindowsRuby#strip_debug does: nothing reads it, and it
  # is most of each file's size, which the cache would hold. The paths are
  # relative to the Ruby's folder, so some 200 files stay within the length
  # of a Windows command line.
  private def strip_debug(root, work)
    files = Dir.glob("{bin/*.dll,lib/ruby/**/*.so}", base: @prefix)
    step(root, work, "strip", {}, "strip", "--strip-debug", *files, chdir: @prefix)
  end

  # Runs one step of the build in the MSYS2 at +root+, its output in a log
  # whose end it prints when the step fails.
  private def step(root, work, name, env, *argv, chdir:)
    @out.puts "+ #{name}"
    in_msys2(root, *argv, env:, chdir:, log: File.join(work, "logs", "#{name}.log"))
  end

  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT
  # SPDX-SnippetCopyrightText: 2026 setdef <kerrick@setdef.com>
  # SPDX-SnippetComment: Adapted from Fledge's tasks/runtime_builder/msys2.rb at 53225de3 (setdef/Fledge), its BUILD_VARIABLES, run, and environment.

  # The variables of the computer's environment that would change what the
  # build compiles, links, or runs Ruby with: a compiler's, its flags,
  # pkg-config's folders, Ruby's own settings, and those of another MSYS2
  # or RubyInstaller, mise.toml's among them.
  BUILD_VARIABLES = %w[
    CC
    CXX
    CPP
    LD
    AR
    CFLAGS
    CXXFLAGS
    CPPFLAGS
    LDFLAGS
    LIBS
    PKG_CONFIG
    PKG_CONFIG_PATH
    PKG_CONFIG_LIBDIR
    PKG_CONFIG_SYSROOT_DIR
    RUBYOPT
    RUBYLIB
    GEM_HOME
    GEM_PATH
    BUNDLE_GEMFILE
    MSYS2_PATH
    MSYSTEM_PREFIX
    MINGW_PREFIX
    RI_DEVKIT
    RUBY_DLL_PATH
  ].freeze

  # Runs +argv+ in the MSYS2 at +root+, from the folder +chdir+: through
  # its bash, with MSYSTEM set, PATH holding only the environment's
  # programs, MSYS2's own, and Windows' System32, and BUILD_VARIABLES
  # unset, so configure scripts and make find this MSYS2's tools and none
  # the computer names. MSYSTEM_CHOST and CONFIG_SITE are set as MSYS2's
  # login shell sets them: a configure script then takes its build triplet
  # from this MSYS2's config.site, and without them from config.guess,
  # which names a Windows build mingw64 where Ruby's architecture is
  # mingw-ucrt. +env+ adds to that.
  private def in_msys2(root, *argv, chdir:, log:, env: {})
    system32 = File.join(ENV.fetch("SystemRoot", "C:/Windows"), "System32")
    environment = {
      **BUILD_VARIABLES.to_h { |name| [name, nil] },
      "MSYSTEM" => @msystem,
      "MSYSTEM_CHOST" => @chost,
      "CONFIG_SITE" => File.join(root, "etc", "config.site"),
      "CHERE_INVOKING" => "1",
      "PATH" => [File.join(root, @folder, "bin"), File.join(root, "usr", "bin"), system32].join(File::PATH_SEPARATOR),
    }.merge(env)
    logged(environment, [
      File.join(root, "usr", "bin", "bash.exe"),
      "-c",
      'cd "$1" && shift && exec "$@"',
      "bash",
      self.class.msys_path(chdir),
      *argv,
], chdir:, log:)
  end
  # SPDX-SnippetEnd

  # Runs +argv+, its output in the file +log+, and fails with the log's end
  # when it fails.
  private def logged(env, argv, chdir:, log:)
    FileUtils.mkdir_p(File.dirname(log))
    return if @runner.run(env, argv, chdir:, log:)

    tail = File.file?(log) ? File.readlines(log).last(150).join : ""
    raise Failure, "#{tail}#{File.basename(argv.first)} #{argv.drop(1).join(' ')} failed; its output is in #{log}"
  end

  # Fails unless the Ruby runs with Windows' own DLLs alone, loads the
  # extensions RubyGems and Bundler need, and makes a TLS connection, and
  # says which Ruby it is.
  private def check
    ruby = File.join(@prefix, "bin", "ruby.exe")
    system32 = File.join(ENV.fetch("SystemRoot", "C:/Windows"), "System32")
    log = File.join("#{@prefix}.work", "logs", "check.log")
    logged({ "PATH" => [File.join(@prefix, "bin"), system32].join(File::PATH_SEPARATOR), "RUBYOPT" => nil, "RUBYLIB" => nil },
      [ruby, "-e", CHECK], chdir: @prefix, log:)
    @out.puts File.read(log)
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  abort "usage: ruby tasks/windows_ruby.rb build" unless ARGV == ["build"]
  prefix = ENV["FERRO_WINDOWS_RUBY"].to_s
  abort "windows_ruby.rb: FERRO_WINDOWS_RUBY names no folder; run it through mise x, on Windows" if prefix.empty?
  msys2 = ENV["MSYS2_PATH"].to_s
  abort "windows_ruby.rb: MSYS2_PATH names no MSYS2; run it through mise x, on Windows" if msys2.empty?
  begin
    puts WindowsRuby.new(prefix:, platform: Gem::Platform.local, tools: File.join(msys2, "usr", "bin")).build
  rescue WindowsRuby::Failure => e
    abort "windows_ruby.rb: #{e.message}"
  end
end
