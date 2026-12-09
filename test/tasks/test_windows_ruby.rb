# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "stringio"
require "tmpdir"
require "yaml"
require_relative "../../tasks/windows_ruby"

# Tests tasks/windows_ruby.rb (docs/contributors/design/setup.md, "Ruby 4.1
# on Windows"): what it downloads, checks, and runs to build Ruby 4.1, with
# a runner that records each command and does what the command would leave
# behind, and downloads made from nothing, so the tests run on every system,
# start nothing, and make no network request.
class TestWindowsRuby < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The fingerprint of the key the base archive is signed with.
  FINGERPRINT = "0EBF782C5D53F7E5FB02A66746BD761F7A49B0EC"

  # Records each command, and leaves what it would: the unpacked base and
  # keyring, the unpacked sources, gpgv's status, and the check's output.
  class Runner
    attr_reader :commands, :extconf
    attr_accessor :failing, :signer

    def initialize(armored)
      @armored = armored
      @commands = []
      @signer = FINGERPRINT
    end

    def run(env, argv, chdir:, log:)
      @commands << [env, argv, chdir]
      File.write(log, "#{argv.first} ran\n")
      return false if failing && argv.join(" ").include?(failing)

      act(argv)
      true
    end

    # MSYS2's programs read /c/x as C:/x.
    private def windows(path) = Gem.win_platform? ? path.sub(%r{\A/([a-z])(?=/)}) { "#{Regexp.last_match(1).upcase}:" } : path

    private def act(argv)
      program = File.basename(argv.first)
      if program == "bash.exe" && argv[2].start_with?("set -o pipefail")
        unpack(windows(argv[4]), windows(argv[5]))
      elsif program == "bash.exe" && argv[5] == "tar"
        source(windows(argv[9]))
      elsif program == "bash.exe" && argv[5] == "./configure" && File.basename(windows(argv[4])) == "ruby"
        @extconf = File.read(File.join(windows(argv[4]), "ext", "openssl", "extconf.rb"))
        @prefix = argv.find { |argument| argument.start_with?("--prefix=") }.delete_prefix("--prefix=")
        @deps = argv.find { |argument| argument.start_with?("--with-openssl-dir=") }.delete_prefix("--with-openssl-dir=")
      elsif program == "bash.exe" && argv[5, 2] == %w[make install-nodoc]
        install_ruby
      end
    end

    # What make install-nodoc leaves in the prefix: ruby.exe and the
    # rbconfig.rb that records the options configure took, the libraries'
    # folder among them.
    private def install_ruby
      FileUtils.mkdir_p(File.join(@prefix, "bin"))
      library = File.join(@prefix, "lib", "ruby", "4.1.0+8")
      options = ["--without-git", "--prefix=#{@prefix}", *%w[openssl libyaml libffi zlib].map { |name| "--with-#{name}-dir=#{@deps}" }, "--without-gmp"]
      write(File.join(library, "x64-mingw-ucrt", "rbconfig.rb"), %(  CONFIG["configure_args"] = "#{options.map { |option| " '#{option}'" }.join}"\n))
    end

    private def unpack(archive, into)
      case File.basename(archive)
      when /\Amsys2-base/ then touch(File.join(into, "msys64", "usr", "bin", "bash.exe"))
      when /\Amsys2-keyring/ then write(File.join(into, "usr", "share", "pacman", "keyrings", "msys2.gpg"), @armored)
      end
    end

    private def source(folder)
      write(File.join(folder, "ext", "openssl", "extconf.rb"), %(have_library("ssl")\ncreate_makefile("openssl")\n)) if File.basename(folder) == "ruby"
    end

    private def touch(path) = write(path, "")

    private def write(path, text)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, text)
    end
  end

  def setup
    @dir = File.realpath(Dir.mktmpdir("windows_ruby"))
    @prefix = File.join(@dir, "cache", "ferro", "windows-ruby-0123456789abcdef")
    @fetched = []
    @failing_urls = []
    @armored = armor("a key".b)
    @runner = Runner.new(@armored)
    @out = StringIO.new
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  # An ASCII-armored public key block holding +bytes+.
  private def armor(bytes, crc: WindowsRuby.crc24(bytes))
    checksum = [[crc].pack("N").byteslice(1, 3)].pack("m0")
    "-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n#{[bytes].pack('m0')}\n=#{checksum}\n-----END PGP PUBLIC KEY BLOCK-----\n"
  end

  private def pins
    YAML.safe_load_file(WindowsRuby::PINS)
  end

  # Downloads nothing: writes the file a pin names, the key armored, and
  # records each URL asked for.
  private def fetch
    lambda do |url, sha256, dir, out:, pinned_in:|
      @fetched << [url, sha256, dir, pinned_in, out]
      raise PrecompiledRubies::Failure, "#{url} answered 404 Not Found" if @failing_urls.include?(url)

      FileUtils.mkdir_p(dir)
      path = File.join(dir, File.basename(url))
      File.write(path, url.include?("keys.openpgp.org") ? @armored : url)
      path
    end
  end

  private def ruby(platform = "x64-mingw-ucrt", prefix: @prefix)
    WindowsRuby.new(prefix:, platform:, tools: File.join(@dir, "msys2", "usr", "bin"), runner: @runner, fetch:, out: @out)
  end

  # gpgv prints its status lines to the log the runner writes; the tests'
  # gpgv signs everything with FINGERPRINT's key.
  private def build(platform = "x64-mingw-ucrt")
    runner = @runner
    signer = -> { "[GNUPG:] VALIDSIG #{'A' * 40} 2026-11-20 1763600000 0 4 0 1 10 00 #{runner.signer}\n" }
    original = runner.method(:run)
    runner.define_singleton_method(:run) do |env, argv, chdir:, log:|
      result = original.call(env, argv, chdir:, log:)
      File.write(log, signer.call) if File.basename(argv.first) == "gpgv.exe"
      File.write(log, "ruby 4.1.0dev (2026-12-08 master fa7fcd4952) +PRISM [x64-mingw-ucrt]\n4.1.0+8") if File.basename(argv.first) == "ruby.exe"
      result
    end
    ruby(platform).build
  end

  private def commands = @runner.commands.map { |_, argv, _| argv }

  # The command each step of the build ran in its MSYS2, after bash's cd.
  private def steps = commands.select { |argv| File.basename(argv.first) == "bash.exe" && argv[2].start_with?("cd ") }.map { |argv| argv.drop(5) }

  def test_it_builds_only_for_the_two_windows_platforms
    error = assert_raises(WindowsRuby::Failure) { ruby("x86_64-linux") }

    assert_equal "Ruby 4.1 is built for x64-mingw-ucrt and aarch64-mingw-ucrt, not x86_64-linux", error.message
  end

  # It empties the folder it builds into, so it must be one of its own.
  def test_a_folder_that_is_not_absolute_or_is_a_root_is_refused
    assert_raises(WindowsRuby::Failure) { ruby(prefix: "windows-ruby") }
    assert_raises(WindowsRuby::Failure) { ruby(prefix: "/") }
  end

  def test_a_finished_build_is_left_alone
    FileUtils.mkdir_p(@prefix)
    File.write(File.join(@prefix, WindowsRuby::DONE), "")

    assert_equal @prefix, ruby.build
    assert_empty @runner.commands
    assert_empty @fetched
  end

  def test_it_builds_ruby_and_says_which_ruby_it_built
    assert_equal @prefix, build

    assert_path_exists File.join(@prefix, WindowsRuby::DONE)
    refute_path_exists "#{@prefix}.work", "the MSYS2, the sources, and the libraries go once Ruby is built"
    assert_includes @out.string, "ruby 4.1.0dev (2026-12-08 master fa7fcd4952)"
    assert_includes @out.string, "Built Ruby in #{@prefix}"
  end

  # Every file comes from a pin, with its SHA-256, into one folder beside
  # the Ruby's, which later builds take a file from when its SHA-256
  # matches.
  def test_every_file_it_downloads_is_pinned_and_kept_beside_the_ruby
    build
    msys2 = pins.fetch("msys2")
    expected = [
      msys2.dig("base", "signature", "key", "url"),
      msys2.dig("base", "url"),
      msys2.dig("base", "signature", "url"),
      msys2.dig("keyring", "url"),
      *msys2.dig("packages", "x64-mingw-ucrt").keys.flat_map { |path| ["#{WindowsRuby::MIRROR}#{path}", "#{WindowsRuby::MIRROR}#{path}.sig"] },
      *%w[zlib libyaml libffi openssl].map { |name| pins.dig("libraries", name, "url") },
      pins.dig("ruby", "url"),
    ]

    assert_equal expected, @fetched.map(&:first)
    assert_equal [File.join(@dir, "cache", "ferro", "downloads")], @fetched.map { |fetched| fetched[2] }.uniq
    assert_equal ["tasks/windows_ruby.yml"], @fetched.map { |fetched| fetched[3] }.uniq
    assert_equal pins.dig("ruby", "sha256"), @fetched.last[1]
    assert_equal msys2.dig("packages", "x64-mingw-ucrt").values.first.fetch("signature"), @fetched[5][1]
  end

  # mirror.msys2.org may have dropped an old version, which MSYS2's
  # repository keeps.
  def test_a_file_the_mirror_does_not_serve_comes_from_msys2_s_repository
    path = pins.dig("msys2", "packages", "x64-mingw-ucrt").keys.first
    @failing_urls << "#{WindowsRuby::MIRROR}#{path}"

    _, err = capture_io { build }

    assert_includes @fetched.map(&:first), "#{WindowsRuby::REPOSITORY}#{path}"
    assert_includes err, "trying #{WindowsRuby::REPOSITORY}#{path}"
  end

  def test_a_file_no_url_serves_stops_the_build
    @failing_urls << pins.dig("ruby", "url")

    error = assert_raises(WindowsRuby::Failure) { build }

    assert_includes error.message, "404 Not Found"
    refute_path_exists File.join(@prefix, WindowsRuby::DONE)
  end

  # The base archive is signed by the key MSYS2 signs its installers with,
  # by its fingerprint, and each package by a key of the pinned keyring,
  # with nothing but those keys in the keyring gpgv reads.
  def test_each_signature_is_checked_against_its_own_keyring
    build
    gpgv = commands.select { |argv| File.basename(argv.first) == "gpgv.exe" }
    keyrings = gpgv.map { |argv| File.basename(argv[2]) }

    assert_equal ["msys2-installer.gpg", *Array.new(pins.dig("msys2", "packages", "x64-mingw-ucrt").size, "msys2-packagers.gpg")], keyrings
    assert_equal %w[--status-fd 1], gpgv.first[3, 2]
  end

  def test_a_base_signed_by_another_key_stops_the_build
    @runner.signer = "B" * 40

    error = assert_raises(WindowsRuby::Failure) { build }

    assert_equal "#{pins.dig('msys2', 'base', 'url')} is not signed by #{FINGERPRINT}", error.message
  end

  # The bootstrap MSYS2's tools unpack and check, first on PATH.
  def test_the_tools_of_the_msys2_mise_toml_pins_unpack_and_check
    build
    tools = File.join(@dir, "msys2", "usr", "bin")
    unpacks = @runner.commands.select { |_, argv, _| argv[2].to_s.start_with?("set -o pipefail") }

    refute_empty unpacks
    unpacks.each do |env, argv, _|
      assert_equal File.join(tools, "bash.exe"), argv.first
      assert_equal tools, env.fetch("PATH").split(File::PATH_SEPARATOR).first
    end
  end

  def test_each_step_runs_in_the_build_s_own_msys2_with_the_computer_s_compiler_settings_unset
    build
    root = File.join("#{@prefix}.work", "msys64")
    env, argv, = @runner.commands.find { |_, command, _| command[2].to_s.start_with?("cd ") }

    assert_equal File.join(root, "usr", "bin", "bash.exe"), argv.first
    assert_equal "UCRT64", env["MSYSTEM"]
    assert_equal "x86_64-w64-mingw32", env["MSYSTEM_CHOST"]
    assert_equal File.join(root, "ucrt64", "bin"), env["PATH"].split(File::PATH_SEPARATOR).first
    %w[CC CFLAGS PKG_CONFIG_PATH MSYS2_PATH RI_DEVKIT RUBYOPT].each { |name| assert env.key?(name) && env[name].nil?, name }
  end

  def test_the_libraries_build_static_and_before_ruby
    build
    configures = steps.select { |argv| %w[./configure ./Configure].include?(argv.first) }

    assert_equal 5, configures.size
    assert_includes configures[0], "--static"
    configures[1..2].each { |argv| assert_includes argv, "--disable-shared" }
    assert_equal %w[./Configure mingw64 no-shared], configures[3].first(3)
    refute_includes configures[3], "no-asm"
    assert_includes steps, [
      "make",
      "-j#{Etc.nprocessors}",
      "build_libs",
      "OPENSSLDIR=C:/Program Files/Common Files/SSL",
      "ENGINESDIR=C:/Program Files/Common Files/SSL/engines-3",
      "MODULESDIR=C:/Program Files/Common Files/SSL/ossl-modules",
]
  end

  def test_ruby_is_configured_as_fledge_configures_its_windows_ruby
    build
    configure = steps.select { |argv| argv.first == "./configure" }.last
    deps = File.join("#{@prefix}.work", "deps")

    assert_equal [
      "./configure",
      "--without-git",
      "--prefix=#{@prefix}",
      "--enable-shared",
      "--without-baseruby",
      "--target=x86_64-w64-mingw32",
      "--disable-install-doc",
      "--disable-install-rdoc",
      "--with-openssl-dir=#{deps}",
      "--with-libyaml-dir=#{deps}",
      "--with-libffi-dir=#{deps}",
      "--with-zlib-dir=#{deps}",
      "--without-gmp",
      "LDFLAGS=-static-libgcc",
], configure
    assert_equal ["make", "install-nodoc"], steps[-2]
  end

  # ARM64 builds in CLANGARM64, with an OpenSSL target the pins carry, and
  # clang, which refuses -static-libgcc.
  def test_arm64_builds_with_clang_and_the_pinned_openssl_target
    build("aarch64-mingw-ucrt")
    openssl = steps.find { |argv| argv.first == "./Configure" }
    config = openssl.find { |argument| argument.start_with?("--config=") }
    ruby = steps.select { |argv| argv.first == "./configure" }.last

    assert_equal %w[./Configure mingwarm64], openssl.first(2)
    assert_includes openssl, "no-asm"
    assert config
    assert_includes ruby, "--target=aarch64-w64-mingw32"
    refute_includes ruby, "LDFLAGS=-static-libgcc"
    assert_equal "CLANGARM64", @runner.commands.last(2).first[0]["MSYSTEM"]
    assert_equal pins.dig("msys2", "packages", "aarch64-mingw-ucrt").size, commands.count { |argv| File.basename(argv.first) == "gpgv.exe" } - 1
  end

  # mkmf reads configure_args back for every extension's dir_config, so a
  # gem that calls dir_config("openssl") would look in the folder the build
  # deletes.
  def test_rbconfig_keeps_no_option_that_names_a_folder_of_the_build
    build
    rbconfig = File.read(File.join(@prefix, "lib", "ruby", "4.1.0+8", "x64-mingw-ucrt", "rbconfig.rb"))

    assert_includes rbconfig, %( '--without-git' '--prefix=#{@prefix}' '--without-gmp'")
    refute_includes rbconfig, "#{@prefix}.work"
  end

  def test_forgetting_the_libraries_folder_removes_its_options_alone
    text = %(CONFIG["configure_args"] = " '--prefix=C:/ruby' '--with-openssl-dir=C:/a.work/deps' '--with-zlib-dir=C:/a.work/deps' '--without-gmp'"\n)

    assert_equal %(CONFIG["configure_args"] = " '--prefix=C:/ruby' '--without-gmp'"\n), WindowsRuby.forget_libraries(text, "C:/a.work/deps")
  end

  # A dot in the folder's name matches only a dot, and any other --with
  # option is a folder the build did not expect.
  def test_an_option_that_names_another_folder_stops_the_build
    error = assert_raises(WindowsRuby::Failure) { WindowsRuby.forget_libraries(" '--with-zlib-dir=C:/aXwork/deps'", "C:/a.work/deps") }

    assert_includes error.message, "'--with-zlib-dir=C:/aXwork/deps'"
  end

  def test_openssl_s_extconf_names_winsock_s_library_before_ruby_s
    edited = WindowsRuby.edit_openssl_extconf(%(have_library("ssl")\ncreate_makefile("openssl")\n))

    assert_equal %(have_library("ssl")\n$LOCAL_LIBS = "-lws2_32 \#{$LOCAL_LIBS}"\ncreate_makefile("openssl")\n), edited
    error = assert_raises(WindowsRuby::Failure) { WindowsRuby.edit_openssl_extconf("create_makefile('openssl')\n") }
    assert_includes error.message, "no longer makes its Makefile"
  end

  def test_ruby_s_source_has_openssl_s_extconf_edited_before_configure
    build

    assert_includes @runner.extconf, %($LOCAL_LIBS = "-lws2_32 \#{$LOCAL_LIBS}"\ncreate_makefile("openssl"))
  end

  # Debug information is most of the DLL's and the extensions' size, and
  # nothing reads it.
  def test_the_dll_and_the_extensions_are_stripped_of_debug_information
    @runner.define_singleton_method(:act) do |argv|
      super(argv)
      %w[bin/x64-ucrt-ruby410.dll lib/ruby/4.1.0+8/x64-mingw-ucrt/zlib.so].each { |path| touch(File.join(@prefix, path)) } if argv[5, 2] == %w[make install-nodoc]
    end
    build

    assert_equal %w[strip --strip-debug bin/x64-ucrt-ruby410.dll lib/ruby/4.1.0+8/x64-mingw-ucrt/zlib.so], steps.last
  end

  # A step that fails stops the build with the end of its log, and leaves
  # no finished build.
  def test_a_failed_step_stops_the_build_with_its_log
    @runner.failing = "install-nodoc"

    error = assert_raises(WindowsRuby::Failure) { build }

    assert_includes error.message, "bash.exe ran"
    assert_includes error.message, "install-nodoc failed; its output is in"
    refute_path_exists File.join(@prefix, WindowsRuby::DONE)
  end

  # The check runs the Ruby with Windows' own folder alone besides its own,
  # so a DLL of an MSYS2 it needed would fail it.
  def test_the_ruby_is_checked_with_windows_own_dlls_alone
    build
    env, argv, = @runner.commands.last

    assert_equal File.join(@prefix, "bin", "ruby.exe"), argv.first
    system32 = File.join(ENV.fetch("SystemRoot", "C:/Windows"), "System32")

    assert_equal [File.join(@prefix, "bin"), system32].join(File::PATH_SEPARATOR), env.fetch("PATH")
    assert_includes argv.last, "OpenSSL::SSL::SSLSocket"
  end

  def test_msys2_names_a_windows_path_by_its_drive
    assert_equal "/c/Users/x", WindowsRuby.msys_path("C:\\Users\\x")
    assert_equal "/d/a", WindowsRuby.msys_path("D:/a")
    assert_equal "/home/x", WindowsRuby.msys_path("/home/x")
  end

  def test_armor_decodes_to_its_bytes_and_a_wrong_checksum_is_refused
    assert_equal "some bytes".b, WindowsRuby.dearmor(armor("some bytes".b))
    assert_raises(WindowsRuby::Failure) { WindowsRuby.dearmor(armor("some bytes".b, crc: 1)) }
    assert_raises(WindowsRuby::Failure) { WindowsRuby.dearmor("no key here") }
  end

  # RFC 4880's CRC-24 gives 0x21CF02 for "123456789", the check value of
  # CRC-24/OPENPGP.
  def test_the_armor_s_checksum_is_openpgp_s_crc_24
    assert_equal 0x21CF02, WindowsRuby.crc24("123456789")
  end

  def test_a_signature_is_good_only_where_gpgv_says_validsig_by_the_key_asked_for
    status = "[GNUPG:] NEWSIG\n[GNUPG:] GOODSIG 46BD761F7A49B0EC MSYS2\n[GNUPG:] VALIDSIG #{'A' * 40} 2026-11-20 1763600000 0 4 0 1 10 00 #{FINGERPRINT}\r\n"

    assert WindowsRuby.validly_signed?(status, FINGERPRINT)
    assert WindowsRuby.validly_signed?(status)
    refute WindowsRuby.validly_signed?(status, "B" * 40)
    refute WindowsRuby.validly_signed?("[GNUPG:] BADSIG 46BD761F7A49B0EC MSYS2\n")
  end

  # Each pin names its file and its SHA-256, and each MSYS2 package its
  # signature's, for both platforms.
  def test_every_pin_has_a_sha_256
    sha256 = /\A\h{64}\z/

    [
      pins.fetch("ruby"),
      *pins.fetch("libraries").values,
      pins.dig("msys2", "base"),
      pins.dig("msys2", "base", "signature"),
      pins.dig("msys2", "base", "signature", "key"),
      pins.dig("msys2", "keyring"),
].each do |pin|
      assert_match sha256, pin.fetch("sha256"), pin["url"]
      assert pin.fetch("url").start_with?("https://"), pin["url"]
    end
    WindowsRuby::ENVIRONMENTS.each_key do |platform|
      packages = pins.dig("msys2", "packages", platform)

      refute_empty packages, platform
      packages.each_value { |pin| assert_match(sha256, pin.fetch("sha256")) && assert_match(sha256, pin.fetch("signature")) }
    end
  end

  # mise.toml names the Ruby's folder for the builder and its pins, so a
  # change to either builds a Ruby of its own, and CI's cache of the Ruby
  # is keyed by the same files.
  def test_the_folder_and_ci_s_cache_are_named_for_the_builder_and_its_pins
    mise = File.read(File.join(ROOT, "mise.toml"))[/^FERRO_WINDOWS_RUBY = .*$/]
    ci = File.read(File.join(ROOT, ".github/workflows/ci.yml"))
    files = %w[tasks/windows_ruby.rb tasks/windows_ruby.yml]

    files.each { |file| assert_includes mise, %((config_root ~ "/#{file}") | hash_file(len=8)) }
    keys = ci.scan(/key: windows-ruby-.*$/)

    refute_empty keys
    keys.each { |key| assert_includes key, "hashFiles('#{files.join("', '")}')" }
  end
end
