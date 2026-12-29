# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../../tasks/package_check"
require_relative "../../tasks/platform_gem"

# Tests the precompiled gem (docs/contributors/design/repository.md,
# "Builds") against a throwaway gem in its own git repository, built with
# the real gem command and compiled with its own extconf.rb and the real
# make, whose Makefile copies a file where Cargo would build the extension,
# and whose install rule copies it into sitearchdir, marking it, as
# rb_sys's sets a Mac extension's install name there.
class TestPlatformGem < Minitest::Test
  include OwnCargoHome

  def setup
    @root = Dir.mktmpdir("platform_gem")
    use_own_cargo_home
    write("fixture/fixture.gemspec", <<~RUBY)
      Gem::Specification.new do |spec|
        spec.name = "fixture"
        spec.version = "0.0.1"
        spec.summary = "Fixture"
        spec.authors = ["Fixture"]
        spec.license = "MIT"
        spec.homepage = "https://example.com"
        spec.required_ruby_version = ">= 3.0"
        spec.files = IO.popen(%w[git ls-files -z -- lib ext], chdir: __dir__, &:read).split("\\x0")
        spec.extensions = ["ext/fixture/extconf.rb"]
        spec.add_dependency "rb_sys", "~> 0.9"
      end
    RUBY
    write("fixture/lib/fixture.rb", "module Fixture; PART = 42; end\n")
    # What the extension holds says how extconf.rb was run: its options, and
    # whether it saw the repository's shared target directory.
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      File.write("payload", "compiled \#{ARGV.inspect} target=\#{ENV.fetch('RB_SYS_CARGO_TARGET_DIR', 'unset')}")
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\tcp payload \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n" \\
        "\\tprintf ' installed' >> \#{installed}/\#{dll}\\n")
    RUBY
    write(".gitignore", "*.so\n*.bundle\n*.dll\n*.gem\n/tmp/\n")
    git("init", "--quiet")
    git("add", ".")
    git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.com", "commit", "--quiet", "-m", "fixture")
    @out = StringIO.new
  end

  def teardown
    restore_cargo_home
    FileUtils.remove_entry(@root)
  end

  # The fixtures' Cargo commands wait for no other process's, which they
  # would in a CARGO_HOME the gate's other Cargo commands share, nor for the
  # disk, which they would in a home there, since the tooling's tests keep
  # their temporary folder in memory (OwnCargoHome, MemoryTmpdir).
  def test_cargo_runs_in_a_home_of_the_fixture_s_own_in_the_temporary_folder
    assert_equal Dir.tmpdir, File.dirname(ENV.fetch("CARGO_HOME"))
  end

  private def write(path, content)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.write(File.join(@root, path), content)
  end

  private def git(*)
    system("git", *, chdir: @root, exception: true)
  end

  private def source(ref: nil)
    PlatformGem.source_gem(root: @root, dir: "fixture", gemspec: "fixture.gemspec", work: @root, ref:)
  end

  # A Ruby to build with: this one, standing in for the Ruby +version+ of
  # ABI +abi+.
  private def ruby(version, abi = "4.1.0+5")
    PlatformGem::Ruby.new(executable: Gem.ruby, abi:, version: Gem::Version.new(version), libruby: "x64-ucrt-ruby410.dll")
  end

  private def platform_gem(source: nil, platform: "x86_64-linux", host_os: "linux-gnu", ruby_version: "4.1.0.preview1",
    rubies: [ruby(ruby_version)], reuse: false, cargo_target: nil, system_dir: File.join(@root, "System32"),
    imports: WindowsImports, rust_doc: nil, dependencies: [], extension: "lib/fixture/fixture"
  )
    PlatformGem.new(source: source || self.source, extension:, platform: Gem::Platform.new(platform),
      host_os:, rubies:, reuse:, cargo_target:, out: @out, system_dir:, imports:, rust_doc:, dependencies:)
  end

  # A precompiled gem in @root/pkg, as package:native leaves one there, of
  # +name+ 0.1.0 for +platform+, depending on each gem of +depends+ at
  # exactly 0.1.0, and holding +files+, by path, with their text.
  private def needed_gem(name, platform: Gem::Platform.local, depends: [], files: {})
    dir = File.join(@root, "needed", name)
    FileUtils.mkdir_p(dir)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
      File.write(File.join(dir, path), text)
    end
    spec = Gem::Specification.new do |each|
      each.name = name
      each.version = "0.1.0"
      each.summary = name
      each.authors = ["setdef"]
      each.platform = platform
      each.files = files.keys
      depends.each { |other| each.add_dependency other, "= 0.1.0" }
    end
    FileUtils.mkdir_p(File.join(@root, "pkg"))
    output = File.join(@root, "pkg", spec.file_name)
    Dir.chdir(dir) { Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { Gem::Package.build(spec, false, false, output) } }
    output
  end

  # Lists +dlls+ as the imports of any file it is asked about, as
  # WindowsImports would list a DLL's. A build that is given it reads no
  # file, so a fixture extension need not be a PE file.
  ListedImports = Data.define(:dlls) do
    def of(_path)
      dlls
    end
  end

  # The extension's path in the gem, for the Ruby ABI +abi+.
  private def compiled(abi = "4.1.0+5")
    "lib/fixture/#{abi}/fixture.#{RbConfig::CONFIG['DLEXT']}"
  end

  def test_a_mac_gem_names_no_darwin_version
    assert_equal "arm64-darwin", platform_gem(platform: "arm64-darwin-24", host_os: "darwin24").platform.to_s
  end

  def test_a_linux_gem_names_glibc
    assert_equal "x86_64-linux-gnu", platform_gem(platform: "x86_64-linux", host_os: "linux-gnu").platform.to_s
    assert_equal "aarch64-linux-gnu", platform_gem(platform: "aarch64-linux", host_os: "linux").platform.to_s
  end

  def test_a_linux_gem_built_on_musl_names_musl
    assert_equal "x86_64-linux-musl", platform_gem(platform: "x86_64-linux-musl", host_os: "linux-musl").platform.to_s
  end

  def test_a_windows_gem_keeps_ruby_s_platform
    assert_equal "x64-mingw-ucrt", platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32").platform.to_s
  end

  # Bundler writes a platform's gem into a lockfile only when the Ruby
  # that locks satisfies it, so the gems of one release, built on a
  # preview on one system and on master on another, admit each other's
  # Ruby.
  def test_a_gem_built_on_a_preview_serves_every_prerelease_of_that_release
    requirement = platform_gem(ruby_version: "4.1.0.preview1").required_ruby_version

    %w[4.1.0.preview1 4.1.0.preview2 4.1.0.dev 4.1.0.rc1].each do |prerelease|
      assert requirement.satisfied_by?(Gem::Version.new(prerelease)), "#{requirement} refuses #{prerelease}"
    end
    %w[4.1.0 4.1.1 4.0.9 4.2.0.dev 4.2.0.preview1].each do |other|
      refute requirement.satisfied_by?(Gem::Version.new(other)), "#{requirement} admits #{other}"
    end
  end

  def test_a_gem_built_on_ruby_s_master_serves_the_same_prereleases
    requirement = platform_gem(ruby_version: "4.1.0.dev").required_ruby_version

    assert_equal platform_gem(ruby_version: "4.1.0.preview1").required_ruby_version, requirement
    assert requirement.satisfied_by?(Gem::Version.new("4.1.0.dev"))
    refute requirement.satisfied_by?(Gem::Version.new("4.1.0"))
  end

  def test_a_gem_built_on_a_release_serves_its_minor_version
    requirement = platform_gem(ruby_version: "4.1.2").required_ruby_version

    %w[4.1.0 4.1.2 4.1.9].each { |version| assert requirement.satisfied_by?(Gem::Version.new(version)), version }
    %w[4.1.0.preview1 4.2.0.preview1 4.2.0 4.0.9].each do |other|
      refute requirement.satisfied_by?(Gem::Version.new(other)), "#{requirement} admits #{other}"
    end
  end

  def test_the_requirement_keeps_the_source_gem_s_floor
    requirement = platform_gem(ruby_version: "4.1.0").required_ruby_version(Gem::Requirement.new(">= 4.1.1"))

    refute requirement.satisfied_by?(Gem::Version.new("4.1.0"))
    assert requirement.satisfied_by?(Gem::Version.new("4.1.1"))
  end

  def test_the_gem_compiles_the_source_gem_s_extension_as_rubygems_would_and_has_nothing_to_compile
    target = ENV.fetch("RB_SYS_CARGO_TARGET_DIR", nil)
    ENV["RB_SYS_CARGO_TARGET_DIR"] = File.join(@root, "target")
    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))
    spec = package.spec
    extension = compiled

    assert_equal "x86_64-linux-gnu", spec.platform.to_s
    assert_empty spec.extensions
    assert_equal ["ext/fixture/extconf.rb", "lib/fixture.rb", extension, "lib/fixture/fixture.rb"].sort, spec.files.sort
    assert_empty spec.runtime_dependencies
    assert_equal Gem::Requirement.new(">= 3.0", ">= 4.1.0.a", "< 4.1.0"), spec.required_ruby_version
    assert_equal "compiled [] target=unset installed", read_file(package, extension)
  ensure
    ENV["RB_SYS_CARGO_TARGET_DIR"] = target
  end

  # A gem whose crate the platform's Ferro gems don't use has no extension
  # there, so its gem for the platform runs no extconf.rb as it is built,
  # carries the source gem's files alone, and serves each Ruby that the
  # source gem does.
  def test_a_gem_with_no_extension_on_the_platform_compiles_nothing_and_holds_the_source_gem_s_files
    write("fixture/ext/fixture/extconf.rb", "abort 'extconf.rb ran'\n")
    git("add", ".")
    package = Gem::Package.new(platform_gem(extension: nil).build(File.join(@root, "pkg")))
    spec = package.spec

    assert_equal "x86_64-linux-gnu", spec.platform.to_s
    assert_empty spec.extensions
    assert_equal ["ext/fixture/extconf.rb", "lib/fixture.rb"], spec.files.sort
    assert_empty spec.runtime_dependencies
    assert_equal Gem::Requirement.new(">= 3.0"), spec.required_ruby_version
  end

  # A build that names a folder for Cargo's output keeps each Ruby's in a
  # folder of its own, since rb-sys's build script binds the headers of the
  # Ruby that compiles, and so Cargo's output differs by Ruby. Every gem
  # built into the folder shares each Ruby's, so a gem on the shared
  # libraries finds the crates an earlier gem of the build compiled.
  def test_a_build_given_a_cargo_target_compiles_each_ruby_into_its_own_folder_of_it
    rubies = [ruby("4.0.10", "4.0.0"), ruby("4.1.0.preview1", "4.1.0+5")]
    package = Gem::Package.new(platform_gem(rubies:, cargo_target: File.join(@root, "cargo")).build(File.join(@root, "pkg")))

    assert_equal "compiled [] target=#{File.join(@root, 'cargo', '4.0.0')} installed", read_file(package, compiled("4.0.0"))
    assert_equal "compiled [] target=#{File.join(@root, 'cargo', '4.1.0-5')} installed", read_file(package, compiled("4.1.0+5"))
  end

  # Each Ruby compiles the extension, which lands in a folder named for that
  # Ruby's ABI, and the gem's loader takes the extension's own place.
  def test_the_gem_holds_the_extension_of_each_ruby_in_a_folder_named_for_its_abi
    rubies = [ruby("4.0.10", "4.0.0"), ruby("4.1.0.preview1", "4.1.0+5")]
    package = Gem::Package.new(platform_gem(rubies:).build(File.join(@root, "pkg")))

    assert_equal [
      "ext/fixture/extconf.rb",
      "lib/fixture.rb",
      compiled("4.0.0"),
      compiled("4.1.0+5"),
      "lib/fixture/fixture.rb",
].sort, package.spec.files.sort
    assert_equal "compiled [] target=unset installed", read_file(package, compiled("4.0.0"))
    assert_equal "compiled [] target=unset installed", read_file(package, compiled("4.1.0+5"))
    assert_includes read_file(package, "lib/fixture/fixture.rb"), "abis = %w[4.0.0 4.1.0+5]"
    # REUSE-IgnoreStart
    assert_includes read_file(package, "lib/fixture/fixture.rb"), "# SPDX-License-Identifier: MIT\n"
    # REUSE-IgnoreEnd
  end

  # The fixture's extension, with the shared libraries +beside+ that make
  # install puts beside it, as ferro-std's build puts Rust's standard
  # library, each holding its own name.
  private def extension_with(*beside)
    copies = beside.map { |name| "\\tprintf #{name} > \#{installed}/#{name}\\n" }.join
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      File.write("payload", "compiled")
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\tcp payload \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n#{copies}")
    RUBY
    git("add", ".")
  end

  # ferro-std's extension loads Rust's standard library from its own
  # folder, so the libraries of each Ruby's build are carried in the folder
  # of its ABI, beside its extension.
  def test_the_gem_carries_the_shared_libraries_make_install_puts_beside_each_extension
    extension_with("libcore.so", "libstd-0123abcd.dylib")
    rubies = [ruby("4.0.10", "4.0.0"), ruby("4.1.0.preview1", "4.1.0+5")]
    package = Gem::Package.new(platform_gem(rubies:, rust_doc:).build(File.join(@root, "pkg")))

    %w[4.0.0 4.1.0+5].each do |abi|
      assert_equal "libcore.so", read_file(package, "lib/fixture/#{abi}/libcore.so")
      assert_equal "libstd-0123abcd.dylib", read_file(package, "lib/fixture/#{abi}/libstd-0123abcd.dylib")
    end
  end

  # A gem that uses another's shared library reads the features it was built
  # with beside the extension, so each Ruby's build keeps its record there.
  def test_the_gem_carries_the_record_of_its_library_s_features_beside_each_extension
    extension_with("ferro_core_dylib.dll", "ferro_core_features")
    imports = ListedImports.new(%w[x64-ucrt-ruby410.dll ferro_core_dylib.dll])
    package = Gem::Package.new(platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32", imports:, rust_doc:)
      .build(File.join(@root, "pkg")))

    assert_equal "ferro_core_features", read_file(package, "lib/fixture/4.1.0+5/ferro_core_features")
  end

  # A Windows extension may import the DLLs the gem carries beside it, and
  # those DLLs are held to what Windows and Ruby provide, as the extension
  # is.
  def test_a_windows_extension_may_import_the_dlls_the_gem_carries_beside_it
    extension_with("core.dll", "std-0123abcd.dll")
    imports = ListedImports.new(%w[x64-ucrt-ruby410.dll core.dll std-0123abcd.dll])
    package = Gem::Package.new(platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32", imports:, rust_doc:)
      .build(File.join(@root, "pkg")))

    assert_includes package.spec.files, "lib/fixture/4.1.0+5/core.dll"
  end

  def test_a_dll_the_gem_carries_that_imports_gccs_runtime_stops_the_build
    extension_with("std-0123abcd.dll")
    imports = ListedImports.new(%w[x64-ucrt-ruby410.dll std-0123abcd.dll libgcc_s_seh-1.dll])
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32", imports:, rust_doc:).build(File.join(@root, "pkg"))
    end

    assert_includes error.message, "imports libgcc_s_seh-1.dll, which neither Windows"
  end

  # A gem that needs another depends on it at an exact version, so each
  # precompiled gem it needs is the file of that version, and those gems'
  # own come before them, as RubyGems installs them.
  def test_the_gems_a_gem_needs_are_the_precompiled_files_of_the_exact_versions_it_depends_on
    std = needed_gem("std", platform: "x64-mingw-ucrt")
    rb_sys = needed_gem("rb_sys", platform: "x64-mingw-ucrt", depends: %w[std])
    spec = Gem::Specification.new do |each|
      each.name = "magnus"
      each.version = "0.2.0"
      each.add_dependency "rb_sys", "= 0.1.0"
      each.add_dependency "std", "= 0.1.0"
      each.add_dependency "rake", "~> 13.0"
    end

    assert_equal [std, rb_sys], PlatformGem.needed(spec, File.join(@root, "pkg"), "x64-mingw-ucrt")
    assert_empty PlatformGem.needed(Gem::Package.new(std).spec, File.join(@root, "pkg"), "x64-mingw-ucrt")
  end

  # The file of each package RubyGems reads or builds in this process.
  PACKAGES_READ = []
  Gem::Package.singleton_class.prepend(Module.new do
    def new(file, *)
      PACKAGES_READ << file
      super
    end
  end)

  # Each gem depends on every gem before it, as a Ferro gem's needs list
  # each gem below it, so a walk that followed every path from the last
  # would read twice as many packages for each gem added.
  def test_the_package_of_each_gem_a_gem_needs_is_read_once
    names = Array.new(12) { |index| "g#{index}" }
    files = names.each_with_index.map { |name, index| needed_gem(name, depends: names.first(index)) }
    spec = Gem::Package.new(files.last).spec
    PACKAGES_READ.clear

    assert_equal files.first(11), PlatformGem.needed(spec, File.join(@root, "pkg"), Gem::Platform.local)
    assert_equal files.first(11), PACKAGES_READ.sort_by { |file| files.index(file) }
  end

  def test_a_needed_gem_with_no_precompiled_file_for_the_platform_stops_the_build
    needed_gem("std", platform: "x64-mingw-ucrt")
    spec = Gem::Specification.new do |each|
      each.name = "rb_sys"
      each.version = "0.1.0"
      each.add_dependency "std", "= 0.1.0"
    end

    error = assert_raises(PlatformGem::Failure) { PlatformGem.needed(spec, File.join(@root, "pkg"), "arm64-darwin") }
    assert_equal "rb_sys 0.1.0 depends on std 0.1.0, and #{File.join(@root, 'pkg')} holds no std-0.1.0-arm64-darwin.gem",
      error.message
  end

  # ferro-rb_sys's extconf.rb loads ferro-std's toolchain from the installed
  # ferro-std, so each Ruby's compile finds the gems it needs installed, as
  # RubyGems installs a gem's dependencies before it compiles it.
  def test_each_ruby_compiles_with_the_gems_it_needs_installed
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      File.write("payload", Gem::Specification.find_by_name("std").version.to_s)
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\tcp payload \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n")
    RUBY
    git("add", ".")
    dependencies = [needed_gem("std", files: { "lib/std.rb" => "" })]
    package = Gem::Package.new(platform_gem(dependencies:).build(File.join(@root, "built")))

    assert_equal "0.1.0", read_file(package, compiled)
  end

  # ferro-rb_sys's extension imports std's DLL, which ferro-std's
  # precompiled gem carries and ferro-rb_sys's doesn't.
  def test_a_windows_extension_may_import_the_dlls_a_gem_it_needs_carries
    extension_with("ferro_rb_sys_dylib.dll")
    imports = ListedImports.new(%w[x64-ucrt-ruby410.dll ferro_rb_sys_dylib.dll std-0123abcd.dll])
    dependencies = [needed_gem("std", files: { "lib/std/4.1.0+5/std-0123abcd.dll" => "", "lib/std/4.0.0/other.dll" => "" })]
    package = Gem::Package.new(platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32", imports:, dependencies:)
      .build(File.join(@root, "built")))

    refute_includes package.spec.files, "lib/fixture/4.1.0+5/std-0123abcd.dll"
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32", imports:).build(File.join(@root, "built"))
    end
    assert_includes error.message, "imports std-0123abcd.dll, which neither"
    imports = ListedImports.new(%w[x64-ucrt-ruby410.dll other.dll])
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32", imports:, dependencies:).build(File.join(@root, "built"))
    end
    assert_includes error.message, "imports other.dll, which neither"
  end

  # The documentation folder of a Rust toolchain, as rustc's component
  # installs it: the standard library's notices, and the license texts.
  private def rust_doc
    write("rust-doc/COPYRIGHT-library.html", "<p>Copyright notices for The Rust Standard Library</p>\n")
    write("rust-doc/licenses/Unicode-3.0.txt", "UNICODE LICENSE V3\n")
    write("rust-doc/licenses/LLVM-exception.txt", "LLVM Exceptions to the Apache 2.0 License\n")
    File.join(@root, "rust-doc")
  end

  # A gem that carries Rust's standard library carries the notices Rust
  # ships for it, and the license texts of the parts of it that are not
  # Rust's own license, Unicode's tables and the LLVM code of
  # compiler-builtins.
  def test_a_gem_that_carries_rusts_standard_library_carries_rusts_notices_for_it
    extension_with("libstd-0123abcd.so")
    package = Gem::Package.new(platform_gem(rust_doc:).build(File.join(@root, "pkg")))

    assert_equal "<p>Copyright notices for The Rust Standard Library</p>\n", read_file(package, PlatformGem::RUST_NOTICES)
    assert_equal "UNICODE LICENSE V3\n", read_file(package, "LICENSES/Unicode-3.0.txt")
    assert_equal "LLVM Exceptions to the Apache 2.0 License\n", read_file(package, "LICENSES/LLVM-exception.txt")
    assert_includes read_file(package, PlatformGem::NOTICES), "Rust's standard library"
    assert_includes read_file(package, PlatformGem::NOTICES), PlatformGem::RUST_NOTICES
  end

  # ferro-std's extension links no crate but std, which comes with the
  # toolchain, so its notices are Rust's alone.
  def test_a_gem_whose_extension_links_no_crate_lists_none
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
    TOML
    extension_with("libstd-0123abcd.so")
    package = Gem::Package.new(platform_gem(rust_doc:).build(File.join(@root, "pkg")))
    notices = read_file(package, PlatformGem::NOTICES)

    assert_includes notices, "Rust's standard library"
    refute_includes notices, "crates below"
    refute_includes @out.string, "Added #{PlatformGem::NOTICES}, for 0 crates"
  end

  def test_a_gem_without_rusts_standard_library_carries_none_of_its_notices
    package = Gem::Package.new(platform_gem(rust_doc:).build(File.join(@root, "pkg")))

    refute_includes package.spec.files, PlatformGem::RUST_NOTICES
  end

  # One gem holds Ruby 4.0's extension and two 4.1 prereleases', so its
  # requirement runs from 4.0 to below 4.1.0, which it holds none for.
  def test_a_gem_for_a_release_and_prereleases_serves_from_the_release_to_below_the_prereleases_release
    rubies = [ruby("4.0.10", "4.0.0"), ruby("4.1.0.preview1", "4.1.0+5"), ruby("4.1.0.dev", "4.1.0+7")]
    requirement = platform_gem(rubies:).required_ruby_version

    assert_equal Gem::Requirement.new(">= 3.0", ">= 4.0", "< 4.1.0"), requirement
    %w[4.0.0 4.0.10 4.1.0.preview1 4.1.0.dev].each do |version|
      assert requirement.satisfied_by?(Gem::Version.new(version)), "#{requirement} refuses #{version}"
    end
    %w[3.4.9 4.1.0 4.1.1 4.2.0.dev].each do |other|
      refute requirement.satisfied_by?(Gem::Version.new(other)), "#{requirement} admits #{other}"
    end
  end

  # The fixture's extension, for a Windows build: a DLL that imports
  # +imports+, which make copies where the extension goes. The system
  # folder holds KERNEL32.dll.
  private def windows_extension(*imports)
    File.binwrite(File.join(@root, "extension.dll"), PortableExecutable.dll(*imports))
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\tcp #{File.join(@root, 'extension.dll')} \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n")
    RUBY
    git("add", ".")
    write("System32/KERNEL32.dll", "")
  end

  # Windows provides the DLLs in its system folder and the API sets, and the
  # Ruby that loads the extension provides its own DLL.
  def test_a_windows_extension_may_import_what_windows_and_ruby_provide
    windows_extension("x64-ucrt-ruby410.dll", "KERNEL32.dll", "api-ms-win-crt-runtime-l1-1-0.dll")
    package = Gem::Package.new(platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32").build(File.join(@root, "pkg")))

    assert_includes package.spec.files, compiled
  end

  # An extension of Rust 1.99's ARM64 MinGW target imported libunwind.dll,
  # which only the build's MSYS2 had (setdef/Ferro#389).
  def test_a_windows_extension_that_imports_a_dll_neither_windows_nor_ruby_provides_stops_the_build
    windows_extension("x64-ucrt-ruby410.dll", "KERNEL32.dll", "libunwind.dll", "ext-ms-win-ntuser-window-l1-1-0.dll")
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(platform: "aarch64-mingw-ucrt", host_os: "mingw32").build(File.join(@root, "pkg"))
    end

    assert_equal "fixture/fixture.#{RbConfig::CONFIG['DLEXT']}, compiled with Ruby 4.1.0.preview1, imports " \
      "libunwind.dll, ext-ms-win-ntuser-window-l1-1-0.dll, which neither Windows (#{File.join(@root, 'System32')}) " \
      "nor Ruby (x64-ucrt-ruby410.dll) provides, so it loads only on a computer that has them", error.message
  end

  # The build asks what it is given for an extension's imports, so what a
  # fixture extension imports is what the stand-in says.
  def test_a_windows_build_asks_the_imports_it_is_given_for_each_extension
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(platform: "aarch64-mingw-ucrt", host_os: "mingw32", imports: ListedImports.new(%w[libunwind.dll]))
        .build(File.join(@root, "pkg"))
    end

    assert_includes error.message, "imports libunwind.dll, which neither Windows"
  end

  def test_a_windows_extension_that_is_no_dll_stops_the_build
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(platform: "x64-mingw-ucrt", host_os: "mingw32").build(File.join(@root, "pkg"))
    end

    assert_match(/is not a PE file\z/, error.message)
  end

  def test_two_rubies_of_one_abi_are_refused
    error = assert_raises(PlatformGem::Failure) do
      platform_gem(rubies: [ruby("4.1.0.preview1"), ruby("4.1.0.preview1")])
    end

    assert_equal "two Rubies to build with have ABI 4.1.0+5", error.message
  end

  # Each Ruby runs extconf.rb by itself, with the bundle's rb_sys and none
  # of Bundler's environment, which is the Ruby running the build's.
  def test_each_ruby_compiles_outside_the_bundle
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      require "rb_sys/version"
      File.write("payload", "RUBYOPT=\#{ENV.fetch('RUBYOPT', 'unset')} GEM_HOME=\#{ENV.fetch('GEM_HOME', 'unset')}")
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\tcp payload \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n")
    RUBY
    git("add", ".")
    variables = %w[RUBYOPT GEM_HOME].to_h { |name| [name, ENV.fetch(name, nil)] }
    ENV.update("RUBYOPT" => "-rbundler/setup", "GEM_HOME" => File.join(@root, "bundle"))
    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))

    assert_equal "RUBYOPT=unset GEM_HOME=unset", read_file(package, compiled)
  ensure
    ENV.update(variables)
  end

  private def read_file(package, path)
    Dir.mktmpdir("unpacked") do |dir|
      package.extract_files(dir)
      File.read(File.join(dir, path))
    end
  end

  # The extension's crate links a crate under Unicode-3.0, whose text the
  # source gem does not ship, so the built gem carries it: the whole build,
  # from cargo metadata to the packed files, not only the pieces
  # test_a_precompiled_gem_needs_the_licenses_of_what_its_extension_links_and_its_source_gem_lacks
  # tests alone.
  def test_the_built_gem_carries_the_license_text_of_a_crate_its_extension_links
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [dependencies]
      licensed = { path = "../licensed" }
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "licensed",
      ]

      [[package]]
      name = "licensed"
      version = "0.0.1"
    TOML
    write("fixture/ext/licensed/Cargo.toml", <<~TOML)
      [package]
      name = "licensed"
      version = "0.0.1"
      edition = "2021"
      license = "Unicode-3.0"

      [lib]
      path = "lib.rs"
    TOML
    write("fixture/ext/licensed/lib.rs", "")
    write("fixture/ext/licensed/LICENSE", "UNICODE LICENSE V3\n")
    git("add", ".")

    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))

    assert_includes package.spec.files, "LICENSES/Unicode-3.0.txt"
    assert_equal "UNICODE LICENSE V3\n", read_file(package, "LICENSES/Unicode-3.0.txt")
    assert_includes @out.string, "Added LICENSES/Unicode-3.0.txt, from licensed 0.0.1"
  end

  # Two crates the extension links are under Unicode-3.0, and the first
  # ships no license file: the built gem takes the text from the second.
  def test_the_built_gem_takes_a_license_text_from_a_later_crate_when_the_first_has_none
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [dependencies]
      bare = { path = "../bare" }
      licensed = { path = "../licensed" }
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "bare"
      version = "0.0.1"

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "bare",
       "licensed",
      ]

      [[package]]
      name = "licensed"
      version = "0.0.1"
    TOML
    %w[bare licensed].each do |name|
      write("fixture/ext/#{name}/Cargo.toml", <<~TOML)
        [package]
        name = "#{name}"
        version = "0.0.1"
        edition = "2021"
        license = "Unicode-3.0"

        [lib]
        path = "lib.rs"
      TOML
      write("fixture/ext/#{name}/lib.rs", "")
    end
    write("fixture/ext/licensed/LICENSE", "UNICODE LICENSE V3\n")
    git("add", ".")

    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))

    assert_equal "UNICODE LICENSE V3\n", read_file(package, "LICENSES/Unicode-3.0.txt")
    assert_includes @out.string, "Added LICENSES/Unicode-3.0.txt, from licensed 0.0.1"
  end

  # The extension's crate links a crate under MIT, which asks that its
  # copyright notice travel with a binary, one with a NOTICE file, and one
  # with no notice at all; the built gem lists what each package holds, and a crate
  # that only the build or a proc macro uses is left out.
  def test_the_built_gem_carries_the_copyright_notices_of_the_crates_its_extension_links
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [dependencies]
      held = { path = "../held" }
      noticed = { path = "../noticed" }
      bare = { path = "../bare" }

      [build-dependencies]
      build_only = { path = "../build_only" }
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/build.rs", "fn main() {}\n")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "bare"
      version = "0.3.0"

      [[package]]
      name = "build_only"
      version = "0.4.0"

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "bare",
       "build_only",
       "held",
       "noticed",
      ]

      [[package]]
      name = "held"
      version = "1.2.0"

      [[package]]
      name = "noticed"
      version = "2.0.0"
    TOML
    crate("held", "1.2.0", license: "MIT", extra: %(authors = ["Ada Holder <ada@example.com>"]\nrepository = "https://example.com/held"))
    write("fixture/ext/held/LICENSE-MIT", "MIT License\n\nCopyright (c) 2020 Ada Holder\nCopyright (c) 2021 Grace Holder\n\nPermission is hereby granted\n")
    crate("noticed", "2.0.0", license: "MIT")
    write("fixture/ext/noticed/LICENSE", "Permission is hereby granted\n")
    write("fixture/ext/noticed/NOTICE", "Noticed\nCopyright 2019 The Noticed Authors\n")
    write("fixture/ext/noticed/COPYRIGHT", "Copyright 2015 The Rust Project Developers\n")
    crate("bare", "0.3.0", license: "MIT")
    write("fixture/ext/bare/LICENSE", <<~TEXT)
      COPYRIGHT AND PERMISSION NOTICE
      The above copyright notice and this permission notice shall be included
      (c) You must retain, in the Source form of any Derivative Works
      Copyright [yyyy] [name of copyright owner]
      Copyright notice and this permission notice shall be included
      Copyright license to reproduce is granted
      Permission is hereby granted
    TEXT
    crate("build_only", "0.4.0", license: "MIT")
    write("fixture/ext/build_only/LICENSE", "Copyright (c) 2018 Build Holder\n")
    git("add", ".")

    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))
    notices = read_file(package, "LICENSE-DEPENDENCIES.md")

    assert_includes package.spec.files, "LICENSE-DEPENDENCIES.md"
    assert_includes notices, "## held 1.2.0"
    assert_includes notices, "License: MIT"
    assert_includes notices, "Authors: Ada Holder <ada@example.com>"
    assert_includes notices, "Repository: https://example.com/held"
    assert_includes notices, "Copyright (c) 2020 Ada Holder"
    assert_includes notices, "Copyright (c) 2021 Grace Holder"
    refute_includes notices, "Permission is hereby granted"
    [
      "COPYRIGHT AND PERMISSION",
      "The above copyright notice",
      "(c) You must retain",
      "[yyyy]",
      "Copyright notice and this",
      "Copyright license to",
].each do |boilerplate|
      refute_includes notices, boilerplate
    end
    assert_includes notices, "## noticed 2.0.0"
    assert_includes notices, "Noticed\nCopyright 2019 The Noticed Authors"
    assert_includes notices, "Copyright notices, from COPYRIGHT:\n\n- Copyright 2015 The Rust Project Developers"
    assert_includes notices, "## bare 0.3.0"
    assert_includes notices, "No copyright notice is in the package's license files."
    refute_includes notices, "build_only"
    refute_includes notices, "Build Holder"
    assert_includes @out.string, "Added LICENSE-DEPENDENCIES.md, for 3 crates"
  end

  # A crate under MIT that derives some of its code from Apache-2.0 work
  # (usage-lib does, from kdl-rs and heck): its NOTICE says so, and its
  # package carries the Apache-2.0 text in a folder of its own, which no
  # license expression names. The built gem quotes that text under the
  # crate, as it quotes the NOTICE, and counts the crate once however many
  # headings its NOTICE has; a license file of a test fixture, which links
  # nothing, stays out.
  def test_the_built_gem_carries_the_license_files_a_crate_holds_beyond_its_license_expression
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [dependencies]
      derived = { path = "../derived" }
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "derived"
      version = "7.4.1"

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "derived",
      ]
    TOML
    crate("derived", "7.4.1", license: "MIT")
    write("fixture/ext/derived/LICENSE", "Permission is hereby granted\n")
    write("fixture/ext/derived/NOTICE.md", <<~TEXT)
      # Third-party notices

      ## kdl-rs and miette

      Taken under Apache-2.0, in `third-party/LICENSE-APACHE-2.0`; and in `lib/third-party/LICENSE-APACHE-2.0`.
    TEXT
    write("fixture/ext/derived/third-party/LICENSE-APACHE-2.0", "Apache License\nVersion 2.0, January 2004\n")
    write("fixture/ext/derived/tests/fixtures/LICENSE", "A fixture's license\n")
    git("add", ".")

    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))
    notices = read_file(package, "LICENSE-DEPENDENCIES.md")
    section = notices[/^## derived 7\.4\.1.*/m]

    assert_includes section, "third-party/LICENSE-APACHE-2.0:\n\n```text\nApache License\nVersion 2.0, January 2004\n```"
    refute_includes notices, "A fixture's license"
    refute_includes section, "Permission is hereby granted"
    assert_includes @out.string, "Added LICENSE-DEPENDENCIES.md, for 1 crates"
  end

  # A patent license can ask that a binary carry its whole text, as the
  # Alliance for Open Media's does in rav1e's PATENTS (section 1.2.1). Its
  # text names no copyright, so the built gem quotes it whole, as it quotes a
  # NOTICE file, from the crate's top folder or one below it.
  def test_the_built_gem_quotes_the_patents_files_of_the_crates_its_extension_links
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [dependencies]
      patented = { path = "../patented" }
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "patented",
      ]

      [[package]]
      name = "patented"
      version = "0.8.1"
    TOML
    crate("patented", "0.8.1", license: "MIT")
    write("fixture/ext/patented/LICENSE", "Permission is hereby granted\n")
    write("fixture/ext/patented/PATENTS", "A Patent License\nReproduce this License with any Implementation.\n")
    write("fixture/ext/patented/third-party/PATENTS", "Another Patent License\n")
    git("add", ".")

    notices = read_file(Gem::Package.new(platform_gem.build(File.join(@root, "pkg"))), "LICENSE-DEPENDENCIES.md")

    assert_includes notices, "PATENTS:\n\n```text\nA Patent License\nReproduce this License with any Implementation.\n```"
    assert_includes notices, "third-party/PATENTS:\n\n```text\nAnother Patent License\n```"
  end

  # cargo metadata resolves every feature of the extension's crate, so its
  # graph keeps an optional crate whose feature is off, which Cargo never
  # compiles. The built gem names only what <tt>cargo tree</tt> reports for
  # the build: the crate behind the default feature is listed and its license
  # text added; neither a crate behind a feature that is off, nor one a weak
  # feature ("dep?/feature") names, which cargo metadata keeps and Cargo
  # does not compile, is.
  def test_the_built_gem_leaves_out_a_crate_behind_a_feature_that_is_off
    write("fixture/ext/fixture/Cargo.toml", <<~TOML)
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [features]
      default = ["on_feature", "std"]
      std = ["weak_off?/std"]
      on_feature = ["dep:switched_on"]
      off_feature = ["dep:switched_off"]

      [dependencies]
      switched_on = { path = "../switched_on", optional = true }
      switched_off = { path = "../switched_off", optional = true }
      weak_off = { path = "../weak_off", optional = true }
    TOML
    write("fixture/ext/fixture/lib.rs", "")
    write("fixture/ext/fixture/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "switched_off",
       "switched_on",
       "weak_off",
      ]

      [[package]]
      name = "switched_off"
      version = "0.0.1"

      [[package]]
      name = "switched_on"
      version = "0.0.1"

      [[package]]
      name = "weak_off"
      version = "0.0.1"
    TOML
    crate("switched_on", "0.0.1", license: "Zlib")
    write("fixture/ext/switched_on/LICENSE", "Copyright (c) 2020 On Holder\n")
    crate("switched_off", "0.0.1", license: "Unicode-3.0")
    write("fixture/ext/switched_off/LICENSE", "Copyright (c) 2021 Off Holder\n")
    crate("weak_off", "0.0.1", license: "ISC", extra: %(\n[features]\nstd = []\n))
    write("fixture/ext/weak_off/LICENSE", "Copyright (c) 2022 Weak Holder\n")
    git("add", ".")

    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))
    notices = read_file(package, "LICENSE-DEPENDENCIES.md")

    assert_includes notices, "## switched_on 0.0.1"
    assert_includes notices, "Copyright (c) 2020 On Holder"
    refute_includes notices, "switched_off"
    refute_includes notices, "Off Holder"
    refute_includes notices, "weak_off"
    refute_includes notices, "Weak Holder"
    assert_includes package.spec.files, "LICENSES/Zlib.txt"
    refute_includes package.spec.files, "LICENSES/Unicode-3.0.txt"
    refute_includes package.spec.files, "LICENSES/ISC.txt"
    assert_includes @out.string, "Added LICENSE-DEPENDENCIES.md, for 1 crates"
  end

  private def crate(name, version, license:, extra: "")
    write("fixture/ext/#{name}/Cargo.toml", <<~TOML)
      [package]
      name = "#{name}"
      version = "#{version}"
      edition = "2021"
      license = "#{license}"
      #{extra}

      [lib]
      path = "lib.rs"
    TOML
    write("fixture/ext/#{name}/lib.rs", "")
  end

  def test_a_failing_extconf_stops_the_build
    write("fixture/ext/fixture/extconf.rb", "abort 'no compiler'\n")
    git("add", ".")

    error = assert_raises(PlatformGem::Failure) { platform_gem.build(File.join(@root, "pkg")) }

    assert_match "extconf.rb failed", error.message
    assert_includes @out.string, "no compiler"
  end

  def test_a_make_that_installs_no_extension_stops_the_build
    write("fixture/ext/fixture/extconf.rb", %(File.write("Makefile", "all:\\n\\ttrue\\ninstall:\\n\\ttrue\\n")\n))
    git("add", ".")

    error = assert_raises(PlatformGem::Failure) { platform_gem.build(File.join(@root, "pkg")) }

    assert_match "make install put no fixture/fixture.#{RbConfig::CONFIG['DLEXT']} in ", error.message
  end

  # The gate fails a cargo step on any warning it prints (CargoOutput), and
  # the precompiled build is one, though make exits zero after one.
  def test_a_compile_that_prints_a_warning_stops_the_build
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\techo 'warning: unused variable: `x`'\\n\\ttouch \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n")
    RUBY
    git("add", ".")

    error = assert_raises(PlatformGem::Failure) { platform_gem.build(File.join(@root, "pkg")) }

    assert_match "warning: unused variable", error.message
    refute_path_exists File.join(@root, "pkg")
  end

  # RUSTFLAGS is how CI's Windows ARM64 job quiets a linker warning, so the
  # compile must hand it to the build as it got it.
  def test_the_compile_passes_rustflags_to_the_build
    write("fixture/ext/fixture/extconf.rb", <<~RUBY)
      require "rbconfig"
      File.write("payload", "RUSTFLAGS=\#{ENV.fetch('RUSTFLAGS', 'unset')}")
      dll = "fixture.\#{RbConfig::CONFIG['DLEXT']}"
      installed = "$(DESTDIR)$(sitearchdir)/fixture"
      File.write("Makefile", "all:\\n\\tcp payload \#{dll}\\n" \\
        "install:\\n\\tmkdir -p \#{installed}\\n\\tcp \#{dll} \#{installed}/\#{dll}\\n")
    RUBY
    git("add", ".")
    rustflags = ENV.fetch("RUSTFLAGS", nil)
    ENV["RUSTFLAGS"] = "-C link-arg=-Wno-unused-command-line-argument"
    package = Gem::Package.new(platform_gem.build(File.join(@root, "pkg")))

    assert_equal "RUSTFLAGS=-C link-arg=-Wno-unused-command-line-argument",
      read_file(package, compiled)
  ensure
    ENV["RUSTFLAGS"] = rustflags
  end

  def test_a_gem_that_builds_with_warnings_does_not_build
    gemspec = File.join(@root, "fixture/fixture.gemspec")
    File.write(gemspec, File.read(gemspec).sub(/^.*homepage.*\n/, ""))

    error = assert_raises(PlatformGem::Failure) { platform_gem.build(File.join(@root, "pkg")) }

    assert_match "no homepage specified", error.message
  end

  def test_a_ref_builds_that_commit_s_sources_and_leaves_no_checkout
    git("tag", "fixture/v0.0.1")
    write("fixture/lib/fixture.rb", "module Fixture; PART = 43; end\n")

    tagged = read_file(Gem::Package.new(source(ref: "fixture/v0.0.1")), "lib/fixture.rb")
    working = read_file(Gem::Package.new(source), "lib/fixture.rb")

    assert_includes tagged, "PART = 42"
    assert_includes working, "PART = 43"
    refute_path_exists File.join(@root, "tmp", "native", "fixture-v0.0.1")
    refute_includes IO.popen(%w[git worktree list], chdir: @root, &:read), "native"
  end

  def test_a_ref_that_names_no_commit_is_refused
    error = assert_raises(PlatformGem::Failure) { source(ref: "fixture/v9.9.9") }

    assert_match "git worktree add", error.message
  end

  private def target
    PackageCheck::Target.new(name: "fixture", dir: "fixture", packaged: %w[lib ext], generated: [], crate: nil,
      extension: "lib/fixture/fixture", smoke: %(require "fixture"\nputs "part \#{Fixture::PART}"\n), reuse: false)
  end

  # A gem for this platform and Ruby, so RubyGems installs it here. Its
  # extension lists no imports: a fixture's is no DLL on Windows, and these
  # tests check delivery, not what an extension imports.
  private def local_gem
    PlatformGem.new(source:, extension: "lib/fixture/fixture", out: @out, imports: ListedImports.new([]))
      .build(File.join(@root, "pkg"))
  end

  # Makes the fixture's extension one Ruby loads: C, which mkmf compiles,
  # and which defines Fixture::NATIVE. +header+ goes at the top of each file.
  private def loadable_extension(header = "")
    write("fixture/ext/fixture/extconf.rb", %(#{header}require "mkmf"\ncreate_makefile("fixture/fixture")\n))
    write("fixture/ext/fixture/fixture.c", <<~C)
      #{header.gsub('#', '//')}#include <ruby.h>

      void Init_fixture(void) {
        rb_define_const(rb_define_module("Fixture"), "NATIVE", INT2FIX(7));
      }
    C
    git("add", ".")
  end

  # The smoke script requires the extension as the gem's code does, so the
  # gem's loader loads the extension compiled for this Ruby.
  def test_a_precompiled_gem_installs_and_runs_its_smoke_script
    loadable_extension
    target = self.target.with(smoke: %(require "fixture/fixture"\nputs "native \#{Fixture::NATIVE}"\n))
    PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, local_gem)

    assert_includes @out.string, "✅ fixture-0.0.1-"
    assert_includes @out.string, "✅ fixture: native 7"
  end

  def test_a_precompiled_gem_with_no_extension_installs_and_runs_its_smoke_script
    package = PlatformGem.new(source:, extension: nil, out: @out).build(File.join(@root, "pkg"))
    checked = PackageCheck::Target.new(name: "fixture", dir: "fixture", packaged: %w[lib ext], generated: [], crate: nil,
      extension: nil, smoke: %(require "fixture"\nputs Fixture::PART\n), reuse: false)
    PackageCheck.new(root: @root, gems: [checked], out: @out).precompiled(checked, package, abis: ["4.1.0"])

    assert_includes @out.string, "with no extension on this platform"
    assert_includes @out.string, "fixture: 42"
  end

  # ferro-rb_sys's precompiled gem depends on ferro-std's at an exact
  # version, so its check installs that gem with it, and the smoke script
  # loads both.
  def test_a_precompiled_gem_installs_with_the_precompiled_gems_it_needs
    loadable_extension
    gemspec = File.read(File.join(@root, "fixture/fixture.gemspec"))
    write("fixture/fixture.gemspec", gemspec.sub(/^end/, %(  spec.add_dependency "std", "= 0.1.0"\nend)))
    git("add", ".")
    target = self.target.with(smoke: %(require "std"\nrequire "fixture/fixture"\nputs "native \#{Fixture::NATIVE}, std \#{Std::PART}"\n))
    built = local_gem
    dependencies = [needed_gem("std", files: { "lib/std.rb" => "module Std; PART = 1; end\n" })]
    PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, built, dependencies:)

    assert_includes @out.string, "✅ fixture: native 7, std 1"
    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, built)
    end
    assert_includes error.message, "std"
  end

  def test_delivery_refuses_a_gem_that_lacks_the_extension_for_a_ruby_of_its_platform
    loadable_extension
    abis = [RbConfig::CONFIG["ruby_version"], "0.0.0+1"]

    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, local_gem, abis:)
    end

    assert_match "lacks its extension for Ruby 0.0.0+1", error.message
  end

  # A Ruby whose ABI the gem holds no extension for, such as a later
  # preview, installs the gem, since its requirement admits every
  # prerelease of a release it serves, and the loader raises what Ruby
  # raises for an extension it cannot load, saying how to install.
  def test_the_loader_on_a_ruby_the_gem_holds_no_extension_for_says_to_install_from_source_with_bundler
    loadable_extension
    package = PlatformGem.new(source:, extension: "lib/fixture/fixture", out: @out,
      rubies: [ruby(Gem.ruby_version.to_s, "0.0.0+1")], imports: ListedImports.new([])).build(File.join(@root, "pkg"))
    lib = File.join(@root, "unpacked")
    Gem::Package.new(package).extract_files(lib)
    script = 'begin; require "fixture/fixture"; rescue LoadError => e; print e.message; end'

    message, status = Open3.capture2(PlatformGem::UNBUNDLED, Gem.ruby, "-I", File.join(lib, "lib"), "-e", script)

    assert status.success?
    assert_equal "fixture 0.0.1 for #{PrecompiledRubies.platform} has its extension compiled for the Ruby ABIs " \
      "0.0.0+1, and this Ruby's ABI (RbConfig::CONFIG[\"ruby_version\"]) is #{RbConfig::CONFIG['ruby_version']}. " \
      "Install from source with Bundler, which compiles the extension for this Ruby, as \"Installation\" in the " \
      "README at https://example.com shows.", message
  end

  def test_the_abis_a_precompiled_gem_holds_are_the_folders_of_its_extension
    files = %w[
      lib/fixture.rb
      lib/fixture/fixture.rb
      lib/fixture/4.0.0/fixture.so
      lib/fixture/4.1.0+5/fixture.so
      lib/fixture/4.1.0+5/other.so
      lib/fixture/deeper/4.0.0/fixture.so
    ]

    assert_equal %w[4.0.0 4.1.0+5], PackageCheck.precompiled_abis("lib/fixture/fixture", files)
  end

  def test_a_gem_with_an_extension_to_compile_is_refused
    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, source)
    end

    assert_match "is for every platform", error.message
    assert_match "has extensions to compile: ext/fixture/extconf.rb", error.message
    assert_match "lacks the loader of its compiled extensions, lib/fixture/fixture.rb", error.message
    assert_match "lacks its compiled extension, lib/fixture/fixture", error.message
  end

  # REUSE-IgnoreStart
  private def licensed(content, license, comment: "#")
    "#{comment} SPDX-FileCopyrightText: 2026 Fixture\n#{comment} SPDX-License-Identifier: #{license}\n#{content}"
  end
  # REUSE-IgnoreEnd

  # Gives the fixture the licensing a gem needs to pass REUSE on its own: a
  # header on each of its files, and the text of each license it uses, which
  # the gem ships. +own+ names the licenses of files added beside lib/fixture.rb.
  private def license_fixture(*own, dependency: nil)
    write("fixture/fixture.gemspec", File.read(File.join(@root, "fixture/fixture.gemspec")).sub("lib ext", "lib ext LICENSES"))
    %w[lib/fixture.rb ext/fixture/extconf.rb].each do |path|
      write("fixture/#{path}", licensed(File.read(File.join(@root, "fixture", path)), "MIT"))
    end
    own.each do |license|
      write("fixture/lib/fixture/#{license.downcase}.rb", licensed("", license))
    end
    (["MIT"] + own).uniq.each do |license|
      write("fixture/LICENSES/#{license}.txt", "#{license}\n")
    end
    write_dependency(dependency) if dependency
    git("add", ".")
  end

  # The extension's crate links a crate under +license+.
  private def write_dependency(license)
    write("fixture/ext/fixture/Cargo.toml", licensed(<<~TOML, "MIT"))
      [package]
      name = "fixture_ext"
      version = "0.0.1"
      edition = "2021"
      license = "MIT"

      [lib]
      path = "lib.rs"

      [dependencies]
      licensed = { path = "../licensed" }
    TOML
    write("fixture/ext/fixture/lib.rs", licensed("", "MIT", comment: "//"))
    write("fixture/ext/fixture/Cargo.lock", licensed(<<~TOML, "MIT"))
      version = 4

      [[package]]
      name = "fixture_ext"
      version = "0.0.1"
      dependencies = [
       "licensed",
      ]

      [[package]]
      name = "licensed"
      version = "0.0.1"
    TOML
    # The crate sits in the fixture's ext folder, so its files are the source
    # gem's, and carry the gem's licensing.
    write("fixture/ext/licensed/Cargo.toml", licensed(<<~TOML, "MIT"))
      [package]
      name = "licensed"
      version = "0.0.1"
      edition = "2021"
      license = "#{license}"

      [lib]
      path = "lib.rs"
    TOML
    write("fixture/ext/licensed/lib.rs", licensed("", "MIT", comment: "//"))
    write("fixture/ext/licensed/LICENSE", licensed("THE TEXT OF #{license}\n", "MIT"))
  end

  # A gem's own files must be permissive: one that may be had only under a
  # share-alike license came from outside the gem, so the build refuses it.
  def test_the_build_refuses_a_gem_with_a_file_under_a_share_alike_license
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    license_fixture("CC-BY-SA-4.0")

    error = assert_raises(PlatformGem::Failure) { platform_gem(reuse: true).build(File.join(@root, "pkg")) }

    assert_includes error.message, "fixture ships files under a share-alike or copyleft license"
    assert_includes error.message, "  lib/fixture/cc-by-sa-4.0.rb"
    refute_includes error.message, "lib/fixture.rb"
  end

  # The notices of a crate the extension links keep that crate's license,
  # copyleft or not, and ship; the check leaves them to the notices.
  def test_the_build_ships_the_notices_of_a_copyleft_crate_its_extension_links
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    license_fixture(dependency: "MPL-2.0")

    package = Gem::Package.new(platform_gem(reuse: true).build(File.join(@root, "pkg")))

    assert_includes package.spec.files, "LICENSES/MPL-2.0.txt"
    assert_includes package.spec.files, "LICENSE-DEPENDENCIES.md"
    assert_includes @out.string, "no copyleft file"
  end

  def test_the_build_checks_nothing_when_the_gem_is_not_to_be_checked
    license_fixture("CC-BY-SA-4.0")

    platform_gem.build(File.join(@root, "pkg"))
  end

  # A gem built on another machine, or before this check, passes through
  # the same one when it is delivered.
  def test_delivery_refuses_a_gem_with_a_file_under_a_share_alike_license
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    license_fixture("CC-BY-SA-4.0")
    package = local_gem
    target = checked_target

    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, package)
    end

    assert_includes error.message, "fixture ships files under a share-alike or copyleft license"
    assert_includes error.message, "  lib/fixture/cc-by-sa-4.0.rb"
  end

  def test_delivery_passes_a_gem_with_a_copyleft_crate_s_notices_and_its_compiled_extension
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    license_fixture(dependency: "MPL-2.0")
    loadable_extension(licensed("", "MIT"))
    package = local_gem
    target = checked_target

    PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, package)

    assert_includes @out.string, "no copyleft file"
  end

  # The shared libraries a gem carries beside its extension, and Rust's
  # notices for its standard library, keep their own licenses, as the
  # compiled extension does.
  def test_delivery_passes_a_gem_with_shared_libraries_and_rusts_notices
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    license_fixture
    loadable_extension(licensed("", "MIT"))
    extconf = File.read(File.join(@root, "fixture/ext/fixture/extconf.rb"))
    write("fixture/ext/fixture/extconf.rb", extconf + <<~'RUBY')
      File.open("Makefile", "a") do |makefile|
        makefile.puts "install-so: beside", "beside:", "\t$(MAKEDIRS) $(RUBYARCHDIR)"
        %w[libcore.so libstd-0123abcd.so].each { |name| makefile.puts "\tprintf #{name} > $(RUBYARCHDIR)/#{name}" }
      end
    RUBY
    git("add", ".")
    package = PlatformGem.new(source:, extension: "lib/fixture/fixture", out: @out, imports: ListedImports.new([]),
      rust_doc:).build(File.join(@root, "pkg"))
    target = checked_target

    PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, package)

    assert_includes @out.string, "no copyleft file"
  end

  # A file the gem's own files lack licensing for still fails, since the
  # notices excuse only what they are.
  def test_delivery_refuses_a_gem_with_an_unlicensed_file
    skip "the REUSE tool is not installed" unless system("reuse", "--version", out: File::NULL, err: File::NULL)

    license_fixture
    write("fixture/lib/fixture/bare.rb", "BARE = 1\n")
    git("add", ".")
    package = local_gem
    target = checked_target

    error = assert_raises(PackageCheck::Failure) do
      PackageCheck.new(root: @root, gems: [target], out: @out).precompiled(target, package)
    end

    assert_includes error.message, "reuse"
  end

  private def checked_target
    target.with(reuse: true)
  end

  # cargo metadata's shape, cut to what missing_licenses reads: the
  # extension's crate links a and b; a links c, a proc macro that reaches
  # d; the crate builds with e.
  private def metadata
    crates = {
      "ext" => ["MIT OR Apache-2.0", "lib"],
      "a" => ["(MIT OR Apache-2.0) AND Unicode-3.0", "lib"],
      "b" => ["Zlib/MIT", "lib"],
      "c" => ["BSD-3-Clause", "proc-macro"],
      "d" => ["ISC", "lib"],
      "e" => ["Unlicense", "lib"],
    }
    packages = crates.map do |name, (license, kind)|
      manifest = File.join(@root, name, "Cargo.toml")
      package = { "id" => name, "name" => name, "version" => "1.0.0", "license" => license }
      package.merge("manifest_path" => manifest, "targets" => [{ "kind" => [kind] }])
    end
    normal = [{ "kind" => nil }]
    deps = { "ext" => [["a", normal], ["b", normal], ["e", [{ "kind" => "build" }]]], "a" => [["c", normal]] }
    deps["c"] = [["d", normal]]
    nodes = crates.keys.map do |name|
      { "id" => name, "deps" => deps.fetch(name, []).map { |pkg, kinds| { "pkg" => pkg, "dep_kinds" => kinds } } }
    end
    { "packages" => packages, "resolve" => { "nodes" => nodes } }
  end

  def test_a_precompiled_gem_needs_the_licenses_of_what_its_extension_links_and_its_source_gem_lacks
    missing = PlatformGem.missing_licenses(metadata, File.join(@root, "ext", "Cargo.toml"), %w[Apache-2.0 MIT])

    assert_equal({ "Unicode-3.0" => ["a"] }, missing.transform_values { |packages| packages.map { |package| package["name"] } })
    assert_empty PlatformGem.missing_licenses(metadata, File.join(@root, "ext", "Cargo.toml"),
      %w[Apache-2.0 MIT Unicode-3.0])
  end

  # Cargo reports a manifest's resolved path, and macOS's temporary folders
  # are reached through a link (/var to /private/var), so the manifest the
  # build names is the same file under another path.
  def test_the_crate_is_found_by_a_path_through_a_symlink
    write("ext/Cargo.toml", "")
    begin
      File.symlink(File.join(@root, "ext"), File.join(@root, "link"))
    rescue NotImplementedError, Errno::EPERM
      skip "this system makes no symlinks"
    end

    missing = PlatformGem.missing_licenses(metadata, File.join(@root, "link", "Cargo.toml"), %w[Apache-2.0 MIT])

    assert_equal ["Unicode-3.0"], missing.keys
  end

  # A build downloads only the crates it compiles, so the metadata the
  # licenses come from may not ask Cargo for the others: a crate that only
  # another platform builds, such as a Windows-only dependency on a Linux
  # runner, is not in the registry cache, and cargo metadata --offline
  # fails on it. The fixture depends on such a crate (windows-link 0.2.1)
  # for an OS no platform has, and fetches for this platform alone into a
  # CARGO_HOME of its own, as a build does. The crate comes from a local
  # registry that lists it and holds no file for it, so the fixture never
  # reaches crates.io: a test that did would stall whenever the index was
  # slow, and fail without a network.
  WINDOWS_LINK_CHECKSUM = "f0805222e57f7521d6a62e36fa9163bc891acd422f971defe97d64e70d0a4fe5"

  def test_the_metadata_asks_only_for_the_crates_this_platform_builds
    write("crate/Cargo.toml", <<~TOML)
      [package]
      name = "crate"
      version = "0.0.1"
      edition = "2021"

      [lib]
      path = "lib.rs"

      [target.'cfg(target_os = "no-such-os")'.dependencies]
      windows-link = "=0.2.1"
    TOML
    write("crate/lib.rs", "")
    write("crate/.cargo/config.toml", <<~TOML)
      [source.crates-io]
      replace-with = "local"

      [source.local]
      local-registry = "../registry"
    TOML
    write("registry/index/wi/nd/windows-link", <<~JSON)
      {"name":"windows-link","vers":"0.2.1","deps":[],"cksum":"#{WINDOWS_LINK_CHECKSUM}","features":{},"yanked":false}
    JSON
    write("crate/Cargo.lock", <<~TOML)
      version = 4

      [[package]]
      name = "crate"
      version = "0.0.1"
      dependencies = [
       "windows-link",
      ]

      [[package]]
      name = "windows-link"
      version = "0.2.1"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      checksum = "#{WINDOWS_LINK_CHECKSUM}"
    TOML

    crate = File.join(@root, "crate")
    metadata = with_env("CARGO_HOME" => File.join(@root, "cargo-home")) do
      fetch_for_this_platform(crate)
      PlatformGem.cargo_metadata(crate)
    end

    nodes = metadata.fetch("resolve").fetch("nodes")

    assert_equal 1, nodes.size
    assert_empty nodes.first.fetch("deps")
  end

  def test_cargo_metadata_that_fails_says_where
    write("crate/Cargo.toml", "this is not a manifest\n")

    error = assert_raises(PlatformGem::Failure) { PlatformGem.cargo_metadata(File.join(@root, "crate")) }

    assert_includes error.message, "cargo metadata failed in #{File.join(@root, 'crate')}"
  end

  private def fetch_for_this_platform(dir)
    target = PlatformGem.host_target(dir)
    output, status = Open3.capture2e("cargo", "fetch", "--locked", "--target", target, chdir: dir)

    assert_predicate status, :success?, output
  end

  private def with_env(changes)
    saved = changes.keys.to_h { |name| [name, ENV.fetch(name, nil)] }
    changes.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| ENV[name] = value }
  end

  def test_a_license_text_comes_from_the_crate_s_license_file
    write("a/LICENSE", "UNICODE LICENSE V3\n")
    package = metadata["packages"].find { |candidate| candidate["name"] == "a" }

    assert_equal "UNICODE LICENSE V3\n", PlatformGem.license_text(package, "Unicode-3.0")
    error = assert_raises(PlatformGem::Failure) do
      PlatformGem.license_text(package.merge("manifest_path" => File.join(@root, "b", "Cargo.toml")), "Unicode-3.0")
    end
    assert_match "has no license file for Unicode-3.0", error.message
  end

  # Rust's API guidelines name a dual-licensed crate's texts LICENSE-APACHE
  # and LICENSE-MIT (C-PERMISSIVE), as utf8_iter 1.1.0 ships them, with no
  # plain LICENSE beside them.
  def test_a_license_text_comes_from_the_file_named_for_the_license_s_short_name
    write("a/LICENSE-APACHE", "Apache License\nVersion 2.0, January 2004\n")
    write("a/LICENSE-MIT", "MIT License\n")
    package = metadata["packages"].find { |candidate| candidate["name"] == "a" }

    assert_equal "Apache License\nVersion 2.0, January 2004\n", PlatformGem.license_text(package, "Apache-2.0")
    assert_equal "MIT License\n", PlatformGem.license_text(package, "MIT")
  end

  def test_the_install_path_holds_no_rust_toolchain
    with_rust = File.join(@root, "rust")
    without = File.join(@root, "plain")
    write("rust/cargo", "")
    write("plain/ruby", "")

    assert_equal without, PackageCheck.path_without_rust([with_rust, without].join(File::PATH_SEPARATOR))
  end
end
