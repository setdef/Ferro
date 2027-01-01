# frozen_string_literal: true

require "etc"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "tmpdir"
require_relative "../gems/rb_sys/ext/ferro_rb_sys/library_crate"
require_relative "../gems/std/ext/ferro_std/notices"
require_relative "../gems/std/ext/ferro_std/std_notices"
require_relative "desktop"
require_relative "ferro_gems"
require_relative "gem_uses"

# Checks that each gem works once packaged, not just in the repository.
#
# The repository hides packaging mistakes. A file the gemspec forgets still
# loads from the working tree, and a crate that leans on the repository's
# Cargo workspace still compiles there. Both broke installed gems before,
# in Tokra, the project Ferro spun out of (Tokra's commit 1c098a3,
# https://github.com/setdef/Tokra/commit/3f6d791). This check builds each
# gem with gem build, then proves the package on its own: its files, its
# Cargo workspace and lockfile, the gems it declares, and a smoke script that loads it in a fresh
# process that sees only the gem and the gems it declares. RBS also loads
# every signature the package ships, by the gem's name alone, as a user's
# <tt>rbs -r</tt> does.
#
# Fast mode (the default gate) unpacks each gem and loads it with the
# native extension the repository already compiled, or, for a gem whose
# development build has test hooks (Target#rebuild), with one compiled
# from the package, so the hooks never reach the check. Full mode installs the
# gems into an empty GEM_HOME, so RubyGems compiles every extension from the
# packaged sources (Tokra's plan 017,
# https://github.com/setdef/Tokra/blob/trunk/doc/contributors/plan/017.md).
#
# Files a gem reads without require (templates, assets) are checked only by
# what its smoke script exercises; the require-all script covers the rest.
class PackageCheck
  # One gem to check.
  #
  # [name] Gem name.
  # [dir] Directory holding the gemspec, relative to the repository.
  # [packaged] Paths the gem ships, relative to +dir+; anything else in the
  #   package is a development file that leaked in.
  # [generated] Globs of git-ignored files the gemspec adds by hand. Their
  #   dotfiles count, and their folders only by the files in them.
  # [crate] Path of the native crate inside the gem, or +nil+.
  # [extension] Path of the compiled extension inside the gem, without its
  #   file extension, or +nil+.
  # [smoke] Ruby source that exercises the gem. ARGV[0] is the gem's
  #   directory.
  # [reuse] Whether the package must pass <tt>reuse lint</tt> on its own,
  #   so it carries its licensing wherever it is unpacked.
  # [rebuild] Whether fast mode compiles the extension again from the
  #   package, with its extconf.rb given the option set FERRO_OPTIONS
  #   chooses for the gem, if any, as RubyGems compiles an install that
  #   chooses it, instead of copying the repository's: true for a gem whose
  #   development build has test hooks (FerroGem#test_hooks), which an
  #   installed gem lacks unless the installer asks for them. False by default.
  # [option_sets] The build options the gem offers at install, by the
  #   label FERRO_OPTIONS gives each (<tt>"rfd:gtk3"</tt>), each with the
  #   arguments that choose it; full mode installs the gem once more with
  #   each, and the smoke script sees the label in FERRO_OPTIONS. None by
  #   default.
  # [library_crates] The crates of other gems' shared libraries that the
  #   gem's Cargo.toml names, which its extconf.rb copies in as it installs:
  #   each the other gem's name, the crate's folder in that gem, and the
  #   folder of this gem it goes in (FerroGem#needed_library_crates). None
  #   by default.
  class Target < Data.define(:name, :dir, :packaged, :generated, :crate, :extension, :smoke, :reuse, :rebuild,
    :option_sets, :library_crates)
    # Creates the description, copying the repository's extension unless
    # +rebuild+ is given, and with no option sets and no library crates
    # unless given.
    def initialize(rebuild: false, option_sets: {}, library_crates: [], **fields)
      super
    end

    # The description of +gem+, a FerroGem. Its patched crates are
    # generated: vendor/patched_crates.rb writes them, git ignores them,
    # and the gemspec adds them (docs/contributors/design/repository.md,
    # "A crate patched in vendor/"). It has no extension on a +platform+
    # the gem builds none on (FerroGem#built_on?).
    def self.of(gem, platform = FerroGem.host_platform)
      extension = gem.extension if gem.built_on?(platform)
      new(name: gem.name, dir: gem.dir, packaged: gem.packaged, crate: gem.crate, extension:,
        generated: gem.patched_crates.map { |folder| "#{folder}/**/*" }, smoke: gem.smoke, reuse: true,
        rebuild: gem.test_hooks, option_sets: gem.option_sets.transform_keys { |set| "#{gem.short_name}:#{set}" },
        library_crates: gem.needed_library_crates.map { |needed, source, folder| [needed.name, source, folder] })
    end

    # The gemspec file name.
    def gemspec
      "#{name}.gemspec"
    end

    # Path of the compiled extension inside the gem, or +nil+.
    def extension_file
      "#{extension}.#{RbConfig::CONFIG['DLEXT']}" if extension
    end
  end

  # Raised when a check fails; the message says what to fix.
  class Failure < StandardError; end

  # The variable that names the option set a smoke script's build has
  # (FerroGem::OPTIONS).
  OPTIONS = FerroGem::OPTIONS

  # Unsets what Bundler and the repository put in a child's environment.
  UNBUNDLED = %w[
    BUNDLE_GEMFILE
    BUNDLE_BIN_PATH
    BUNDLER_SETUP
    BUNDLER_VERSION
    RUBYOPT
    RUBYLIB
    RB_SYS_CARGO_TARGET_DIR
    CARGO_TARGET_DIR
  ]
    .to_h { |name| [name, nil] }.freeze

  # Loads every Ruby file the package ships, so a require between packaged
  # files that names a file the package lacks fails here. ARGV[0] is the
  # gem's directory.
  REQUIRE_ALL = <<~RUBY
    spec_dir = ARGV.fetch(0)
    Dir.glob("lib/**/*.rb", base: spec_dir).sort.each do |file|
      next if file.end_with?("/version.rb")

      require File.join(spec_dir, file)
    end
  RUBY

  # Fails when a script reached past the package under test. ARGV holds the
  # gem directory, the repository root, the mode (+files+, +fast+, or
  # +full+), the gem name, the gems it may activate (itself and its runtime
  # dependencies, transitively, comma-separated), the names of every gem
  # this check builds, and the directory holding those packages.
  ISOLATED = <<~'RUBY'
    gem_dir, repo, mode, name, allowed, ours, packages = ARGV
    roots = [repo, File.realpath(repo)].map { |root| "#{root}/" }
    # The Ruby running this may itself sit in the repository (tmp/rubies),
    # and its own files are no part of the repository.
    prefix = RbConfig::CONFIG["prefix"]
    rubys = [prefix, File.realpath(prefix)].map { |root| "#{root}/" }
    leaked = $LOADED_FEATURES.select { |feature| feature.start_with?(*roots) && !feature.start_with?(*rubys) }
    abort "loaded from the repository instead of the package: #{leaked.join(", ")}" if leaked.any?

    # Default gems ship with Ruby, so any app has them, even when a newer
    # copy of one is installed and activates instead.
    defaults = Gem::Specification.default_stubs.map(&:name)
    activated = Gem.loaded_specs.values.reject { |spec| spec.default_gem? || defaults.include?(spec.name) }
    undeclared = activated.map(&:name) - allowed.split(",")
    abort "#{name} loaded #{undeclared.join(", ")}, which it does not declare" if undeclared.any?

    built = [packages, File.realpath(packages)].map { |root| "#{root}/" }
    stray = activated.select { |spec| ours.split(",").include?(spec.name) }
      .reject { |spec| spec.full_gem_path.start_with?(*built) }
    abort "activated #{stray.map(&:full_gem_path).join(", ")} instead of the package under test" if stray.any?
    if mode == "full"
      loaded = Gem.loaded_specs[name]&.full_gem_path
      unless loaded && File.realpath(loaded) == File.realpath(gem_dir)
        abort "#{name} came from #{loaded.inspect}, not #{gem_dir}"
      end
    end
  RUBY

  # The key of the thread variable that holds where a gem's thread prints
  # (#each_gem_at_once).
  OUT = :ferro_package_check_out

  # [root] The repository root.
  # [gems] The gems to check, in dependency order.
  # [out] Where progress goes.
  # [env] The environment that holds FERRO_OPTIONS, which chooses the
  #   option set a rebuild compiles.
  # [width] How many gems a step of the fast check takes at once.
  def initialize(root:, gems:, out: $stdout, env: ENV, width: self.class.width)
    @root = root
    @gems = gems
    @out = out
    @env = env
    @width = width
  end

  # How many gems the fast check takes at once on a machine with
  # +processors+ processors: one for each, since the processes a gem's steps
  # start keep a processor busy and hold memory while they run.
  def self.width(processors = Etc.nprocessors)
    [processors, 2].max
  end

  # Builds, unpacks, and smoke-tests each gem against the repository's
  # compiled extensions. Each script sees only its own gem's lib directory
  # and those of the gems it declares. Each step checks the gems at once
  # (#each_gem_at_once).
  def fast
    Dir.mktmpdir("ferro-package") do |work|
      built = each_gem_at_once do |gem|
        package = build(gem, work)
        [package, unpack(package, work), Gem::Package.new(package).spec]
      end
      unpacked = @gems.zip(built).to_h { |gem, (_, dir, _)| [gem.name, dir] }
      specs = @gems.zip(built).to_h { |gem, (_, _, spec)| [gem.name, spec] }
      each_gem_at_once do |gem|
        verify_files(gem, unpacked[gem.name])
        verify_licensing(gem, unpacked[gem.name])
        verify_mit_notice(gem, unpacked[gem.name], specs[gem.name])
        write_library_crates(gem, unpacked)
        verify_crate(gem, unpacked[gem.name], specs[gem.name])
        verify_declared(gem, unpacked[gem.name], specs[gem.name])
        verify_signatures(gem, specs, unpacked, work)
        gem.rebuild ? build_extension(gem, unpacked[gem.name], specs[gem.name], work) : copy_extension(gem, unpacked[gem.name])
      end
      env = isolated_env(File.join(work, "gems"))
      each_gem_at_once do |gem|
        allowed = dependency_closure(gem.name, specs)
        libs = allowed.filter_map { |name| unpacked[name] }.map { |dir| File.join(dir, "lib") }
        smoke(gem, env:, load_paths: libs, dir: unpacked[gem.name], mode: "fast", allowed:, work:)
      end
    end
  end

  # The block's value for each gem, run in a thread for each of a few gems
  # at once (#width). Each gem's steps spend their time in the processes they
  # start (gem build, cargo, reuse, a smoke script). What each prints is
  # shown in the gems' order once all have ended, and then the first gem's
  # error, if any, is raised.
  private def each_gem_at_once
    waiting = Queue.new
    @gems.each_with_index { |gem, place| waiting << [gem, place] }
    waiting.close
    printed = @gems.map { StringIO.new }
    results = Array.new(@gems.size)
    errors = Array.new(@gems.size)
    Array.new([@width, @gems.size].min) do
      Thread.new do
        while (gem, place = waiting.pop)
          Thread.current[OUT] = printed[place]
          begin
            results[place] = yield gem
          rescue => e
            errors[place] = e
          end
        end
      end
    end.each(&:join)
    printed.each { |each| @out.print each.string }
    raise errors.compact.first if errors.any?

    results
  end

  # Writes each library crate of +gem+ into its unpacked gem, from the
  # unpacked gem that carries it, as its extconf.rb does when it installs,
  # so that Cargo finds the crates the packaged Cargo.toml names.
  private def write_library_crates(gem, unpacked)
    gem.library_crates.each do |name, source, folder|
      FerroRbSysLibraryCrate.new(source: File.join(unpacked.fetch(name), source), folder:).write(unpacked.fetch(gem.name))
    end
  end

  # Where this thread prints: its gem's StringIO in #each_gem_at_once, or
  # +out+.
  private def out
    Thread.current[OUT] || @out
  end

  # Installs each gem into an empty GEM_HOME, compiling native extensions
  # from the packaged sources, then smoke-tests the installed gems. Then
  # installs each gem again, once for each of its option sets, into a
  # GEM_HOME of the set's own, with the set's arguments after <tt>--</tt>
  # as an installer gives them (<tt>gem install ferro-rfd --
  # --no-default-features --features=gtk3</tt>), and smoke-tests that
  # build, with FERRO_OPTIONS naming the set. The gems it needs are installed
  # first, with no arguments, since RubyGems gives a command's to every gem
  # the command installs, and one that offers features refuses another's.
  def full
    Dir.mktmpdir("ferro-package") do |work|
      home = File.join(work, "gems")
      packages = @gems.to_h { |gem| [gem.name, build(gem, work)] }
      specs = packages.transform_values { |package| Gem::Package.new(package).spec }
      unpacked = packages.transform_values { |package| unpack(package, work) }
      @gems.each do |gem|
        verify_files(gem, unpacked[gem.name])
        verify_declared(gem, unpacked[gem.name], specs[gem.name])
        verify_signatures(gem, specs, unpacked, work)
      end
      env = isolated_env(home).merge(OPTIONS => nil)
      install_dependencies(@gems.flat_map { |gem| dependency_closure(gem.name, specs) }.uniq, home, env, work)
      packages.each_value do |package|
        @out.puts "Installing #{File.basename(package)} (compiling from the packaged sources)..."
        run!(env, Gem.ruby, "-S", "gem", "install", "--local", "--no-document", package, chdir: work)
      end
      @gems.each do |gem|
        smoke(gem, env:, load_paths: [], dir: installed(gem, home), mode: "full",
          allowed: dependency_closure(gem.name, specs), work:)
      end
      @gems.each do |gem|
        gem.option_sets.each do |label, options|
          set_home = File.join(work, "options", label.tr(":", "-"))
          set_env = isolated_env(set_home).merge(OPTIONS => label)
          closure = dependency_closure(gem.name, specs)
          install_dependencies(closure, set_home, set_env, work)
          needed = packages.slice(*closure).except(gem.name).values
          run!(set_env, Gem.ruby, "-S", "gem", "install", "--local", "--no-document", *needed, chdir: work) unless needed.empty?
          @out.puts "Installing #{File.basename(packages[gem.name])} -- #{options.join(' ')} (#{label})..."
          run!(set_env, Gem.ruby, "-S", "gem", "install", "--local", "--no-document", packages[gem.name], "--",
            *options, chdir: work)
          smoke(gem, env: set_env, load_paths: [], dir: installed(gem, set_home), mode: "full", allowed: closure, work:)
        end
      end
    end
  end

  # Installs into +home+ the gems in +names+ that the packages do not
  # provide, from the .gem files this Ruby caches for them: rb_sys, which
  # the packaged extconf.rb files load, and what rb_sys needs. RubyGems
  # deletes GEM_PATH from the environment before it builds an extension,
  # so extconf.rb finds a gem only in GEM_HOME or in Ruby's own gem
  # folder. The bundle's folder (vendor/bundle, where bin/setup installs
  # the bundle) is neither, and a Ruby whose own folder lacks rb_sys
  # failed there with "cannot load such file -- rb_sys/mkmf".
  private def install_dependencies(names, home, env, work)
    files = (names - @gems.map(&:name)).filter_map do |name|
      spec = Gem::Specification.find_all_by_name(name).max_by(&:version)
      next if spec.nil? || spec.default_gem?
      raise Failure, "#{spec.full_name} has no cached gem file, #{spec.cache_file}, to install" unless File.file?(spec.cache_file)

      spec.cache_file
    end
    return if files.empty?

    run!(env, Gem.ruby, "-S", "gem", "install", "--local", "--no-document", "--ignore-dependencies", "--install-dir", home,
      *files, chdir: work)
  end

  # The folder +gem+ installed into under +home+.
  private def installed(gem, home)
    dir = Dir.glob(File.join(home, "gems", "#{gem.name}-[0-9]*")).first
    raise Failure, "#{gem.name} did not install into #{home}" unless dir

    dir
  end

  # Checks a precompiled gem (docs/contributors/design/repository.md,
  # "Precompiled gems"), built here or on another machine: refuses one that
  # is for every platform, has an extension to compile, or lacks its loader
  # or the extension for an ABI in +abis+ (by default, the ABIs it holds),
  # or uses a Ferro gem it doesn't declare; then, with each Ruby in +rubies+, installs it into an empty GEM_HOME
  # with no directory holding cargo or rustc on PATH, failing if RubyGems
  # built anything, and runs the smoke script against the installed gem.
  # The precompiled gems in +dependencies+, those of the gems it needs, as
  # PlatformGem.needed finds them, install with it, as RubyGems installs a
  # gem's dependencies; any other runtime dependency must already be in each
  # Ruby's own gem directory.
  def precompiled(gem, package, rubies: [Gem.ruby], abis: nil, dependencies: [])
    Dir.mktmpdir("ferro-package") do |work|
      spec = Gem::Package.new(package).spec
      verify_precompiled(gem, spec, abis)
      verify_declared(gem, unpack(package, work), spec)
      verify_own_licensing(gem, package, work, spec)
      rubies.each_with_index do |ruby, index|
        home = File.join(work, "gems-#{index}")
        env = isolated_env(home, ruby)
        @out.puts "Installing #{File.basename(package)} with #{ruby}, with no Rust toolchain on PATH..."
        output = run!(env.merge("PATH" => self.class.path_without_rust), ruby, "-S", "gem", "install", "--local",
          "--no-document", *dependencies.map { |file| File.expand_path(file) }, File.expand_path(package), chdir: work)
        if output.include?("Building native extensions")
          raise Failure, "#{File.basename(package)} built an extension as it installed:\n#{output}"
        end

        dir = Dir.glob(File.join(home, "gems", "#{gem.name}-[0-9]*")).first
        raise Failure, "#{gem.name} did not install into #{home}" unless dir

        smoke(gem, env:, load_paths: [], dir:, mode: "full", allowed: dependency_closure(gem.name, { gem.name => spec }),
          work:, ruby:)
      end
    end
  end

  # The ABIs a precompiled gem's +files+ hold an extension for: the folders
  # beside its loader, the extension's path as a Ruby file
  # (PlatformGem#loader_file), that hold a file of the extension's name.
  def self.precompiled_abis(extension, files)
    dir = File.dirname(extension)
    base = File.basename(extension)
    files.filter_map { |file| file[%r{\A#{Regexp.escape(dir)}/([^/]+)/#{Regexp.escape(base)}\.[^/.]+\z}, 1] }.uniq
  end

  # The file, at a precompiled gem's root, that lists what each crate the
  # extension links asks to travel with a binary (PlatformGem).
  DEPENDENCY_NOTICES = FerroStdNotices::FILE

  # Rust's notices for its standard library, at the root of a precompiled
  # gem that carries the library.
  RUST_NOTICES = FerroStdStdNotices::FILE

  # Checks the licensing of a precompiled gem's own files with
  # PackageCheck.verify_licensing, the check the source gem passes. The
  # gem's own files are its files but the compiled extension and the
  # dependency notices (DEPENDENCY_NOTICES), which the build adds for the
  # crates it links and which keep those crates' licenses. The license
  # texts that go with the notices stay, and are told from the gem's own
  # texts by the lint, which calls a text no file names unused. It checks
  # a copy of the gem unpacked in +work+, with those removed: the
  # +extension_files+, each compiled file it holds for each Ruby ABI, and
  # the notices, Rust's for its standard library among them.
  def self.verify_own_licensing(name, package, extension_files, work)
    dir = File.join(work, "own", File.basename(package, ".gem"))
    Gem::Package.new(package).extract_files(dir)
    [*extension_files, DEPENDENCY_NOTICES, RUST_NOTICES].each { |path| FileUtils.rm_f(File.join(dir, path)) }
    verify_licensing(name, dir, unused_texts: true)
  end

  # PATH less each directory that holds cargo or rustc.
  def self.path_without_rust(path = ENV.fetch("PATH", ""))
    tools = %w[cargo rustc].flat_map { |tool| [tool, "#{tool}.exe"] }
    path.split(File::PATH_SEPARATOR).reject do |dir|
      tools.any? { |tool| File.file?(File.join(dir, tool)) }
    end.join(File::PATH_SEPARATOR)
  end

  # Packaged paths that fall outside the gem's +packaged+ list.
  def self.unexpected_files(gem, contents)
    contents.reject do |path|
      gem.packaged.any? { |allowed| path == allowed || path.start_with?("#{allowed.chomp('/')}/") }
    end
  end

  # Working-tree files that the package lacks.
  def self.missing_files(working_tree, contents)
    working_tree - contents
  end

  # Builds the gem. A warning from gem build (a duplicated URI, an invalid
  # license) fails the check, since the gate allows no warnings.
  private def build(gem, work)
    package = File.join(work, "#{gem.name}.gem")
    stdout, stderr = capture!(UNBUNDLED, Gem.ruby, "-S", "gem", "build", gem.gemspec, "--output", package,
      chdir: File.join(@root, gem.dir))
    log = stdout + stderr
    raise Failure, "#{gem.name}: gem build warned:\n#{log}" if log.match?(/^WARNING:/)

    package
  end

  private def verify_own_licensing(gem, package, work, spec)
    return unless gem.reuse

    abis = gem.extension ? self.class.precompiled_abis(gem.extension, spec.files) : []
    folders = abis.map { |abi| "#{File.dirname(gem.extension)}/#{abi}" }
    extension_files = spec.files.select { |file| folders.include?(File.dirname(file)) && File.extname(file) != ".rb" }
    self.class.verify_own_licensing(gem.name, package, extension_files, work)
    out.puts "✅ #{gem.name}: the gem's own files are REUSE-compliant, with no copyleft file"
  end

  private def verify_precompiled(gem, spec, abis)
    problems = []
    problems << "is for every platform" if spec.platform == Gem::Platform::RUBY
    problems << "has extensions to compile: #{spec.extensions.join(', ')}" if spec.extensions.any?
    held = gem.extension ? self.class.precompiled_abis(gem.extension, spec.files) : []
    if gem.extension && !spec.files.include?("#{gem.extension}.rb")
      problems << "lacks the loader of its compiled extensions, #{gem.extension}.rb"
    end
    problems << "lacks its compiled extension, #{gem.extension}" if gem.extension && held.empty?
    missing = gem.extension ? (abis || []) - held : []
    problems << "lacks its extension for Ruby #{missing.join(', ')}" if missing.any?
    raise Failure, "#{spec.full_name} #{problems.join('; ')}" if problems.any?

    built = gem.extension ? "precompiled for Ruby #{held.join(', ')}" : "with no extension on this platform"
    out.puts "✅ #{spec.full_name}: #{built}, and for Ruby #{spec.required_ruby_version}"
  end

  # Fails when the package unpacked in +dir+ uses a Ferro gem that +spec+
  # doesn't declare (GemUses). The smoke script can't show that: it sees
  # every gem that a declared gem brings in.
  private def verify_declared(gem, dir, spec)
    undeclared = GemUses.new(FERRO_GEMS).of(dir, gem.name).except(*spec.runtime_dependencies.map(&:name))
    return if undeclared.empty?

    raise Failure, "#{gem.name} uses gems that its gemspec doesn't declare:\n" +
      undeclared.map { |name, file| "  #{name}, in #{file}" }.join("\n")
  end

  private def unpack(package, work)
    dir = File.join(work, "unpacked", File.basename(package, ".gem"))
    Gem::Package.new(package).extract_files(dir)
    dir
  end

  private def contents(dir)
    Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).reject { |path| File.directory?(File.join(dir, path)) }
  end

  private def verify_files(gem, dir)
    packaged = contents(dir)
    unexpected = self.class.unexpected_files(gem, packaged)
    missing = self.class.missing_files(working_tree(gem), packaged)
    problems = []
    problems << "ships development files:\n#{list(unexpected)}" if unexpected.any?
    problems << "lacks files the repository loads (git add them, or add them to spec.files):\n#{list(missing)}" if missing.any?
    raise Failure, "#{gem.name} #{problems.join("\n")}" if problems.any?

    out.puts "✅ #{gem.name}: #{packaged.size} files, none missing, no development files"
  end

  # Tracked and untracked (not ignored) files under the packaged paths, plus
  # the generated files the gemspec adds by hand. An untracked file is the
  # usual way to lose one: it loads from the working tree, but spec.files
  # comes from git ls-files.
  private def working_tree(gem)
    dir = File.join(@root, gem.dir)
    listed, status = Open3.capture2("git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--",
      *gem.packaged, chdir: dir)
    raise Failure, "git ls-files failed in #{dir}" unless status.success?

    files = listed.split("\x0").select { |path| File.file?(File.join(dir, path)) }
    generated = gem.generated.flat_map { |pattern| Dir.glob(pattern, File::FNM_DOTMATCH, base: dir) }
    files + generated.select { |path| File.file?(File.join(dir, path)) }
  end

  # Resolves the packaged crate with Cargo on its own: no repository
  # workspace above it, no network, and no change to the shipped lockfile.
  # The locked rb-sys crate must also satisfy the gem's rb_sys requirement,
  # since the two halves of rb_sys ship fixes separately.
  private def verify_crate(gem, dir, spec)
    return unless gem.crate

    manifest = File.join(dir, gem.crate, "Cargo.toml")
    output = run!({}, "cargo", "metadata", "--format-version", "1", "--locked", "--offline", "--manifest-path",
      manifest, chdir: dir)
    metadata = JSON.parse(output)
    root = metadata.fetch("workspace_root")
    unless File.realpath(root) == File.realpath(dir)
      raise Failure, "#{gem.name}: the packaged crate resolved workspace #{root}, not the gem's own"
    end
    verify_rb_sys(gem, spec, metadata)

    out.puts "✅ #{gem.name}: #{gem.crate} resolves alone against the packaged Cargo.lock"
  end

  private def verify_licensing(gem, dir)
    return unless gem.reuse

    self.class.verify_licensing(gem.name, dir)
    out.puts "✅ #{gem.name}: the package is REUSE-compliant on its own, with no copyleft file"
  end

  # The file, at the root of each gem under MIT, with that license and the
  # gem's copyright lines (docs/contributors/design/repository.md,
  # "Licenses").
  MIT_NOTICE = "LICENSE-MIT"

  # Fails where a gem under MIT lacks MIT_NOTICE, or where that isn't the
  # license's text with copyright lines in place of its placeholder.
  private def verify_mit_notice(gem, dir, spec)
    return unless spec.licenses.include?("MIT")

    notice = File.join(dir, MIT_NOTICE)
    before, after = File.read(File.join(dir, "LICENSES", "MIT.txt")).split("Copyright (c) <year> <copyright holders>\n")
    lines = /(?:Copyright \(c\) [^<\n][^\n]*\n)+/
    return if File.file?(notice) && File.read(notice, encoding: "UTF-8").match?(/\A#{Regexp.escape(before)}#{lines}#{Regexp.escape(after)}\z/)

    raise Failure, "#{gem.name} is under MIT, and its #{MIT_NOTICE} isn't LICENSES/MIT.txt with the gem's copyright lines"
  end

  # Runs the REUSE tool on the unpacked gem in +dir+, which has no
  # repository around it, so every licensing fact must ship inside the
  # package. Then reads what it found of each file's license, and fails on a
  # file only a copyleft license (COPYLEFT) lets the gem ship: a gem's code
  # is permissive, and so is the documentation of that code, so a
  # share-alike or copyleft file in a package came from outside the gem.
  #
  # With +unused_texts+, a license text in LICENSES that no file names
  # does not fail the lint (<tt>reuse lint</tt> lists the texts apart from
  # the files, and calls such a text unused): a precompiled gem carries the
  # text of each license a crate its extension links is under, and that
  # crate's license is not the gem's to judge (PlatformGem).
  #
  # A failure gives what that run of the lint said, never a second run's,
  # since a lint can fail and then pass (#583). +reuse+ is the command that
  # starts the REUSE tool.
  #
  # The tool lints in this one process (<tt>--no-multiprocessing</tt>). With
  # its pool of worker processes, a lint on CI's Windows runners failed now
  # and then with Python's BrokenProcessPool, which says a worker died
  # (#583). A package is too few files for the pool to save time.
  def self.verify_licensing(name, dir, unused_texts: false, reuse: ["reuse"])
    report, errors, status = Open3.capture3(*reuse, "--no-multiprocessing", "--root", dir, "lint", "--json", chdir: dir)
    compliant = status.success? || (unused_texts && only_unused_texts?(report))
    unless compliant
      raise Failure, "#{name}: reuse lint failed in the package (#{status}):\n#{lint_findings(report, errors)}"
    end
    copyleft = copyleft_files(JSON.parse(report))
    return if copyleft.empty?

    raise Failure, "#{name} ships files under a share-alike or copyleft license, which a permissively licensed " \
      "gem must not:\n#{copyleft.sort.map { |path| "  #{path}" }.join("\n")}"
  end

  # Whether the lint in +report+ found nothing wrong but license texts
  # that no file names.
  def self.only_unused_texts?(report)
    findings(report)&.except("unused_licenses")&.values&.all?(&:empty?)
  end
  private_class_method :only_unused_texts?

  # What a failed <tt>reuse lint --json</tt> said: what it printed on
  # standard error, then each finding of its +report+, or all it printed
  # when that is no report, as from a lint that crashed.
  def self.lint_findings(report, errors)
    found = findings(report)
    return [errors, report].reject(&:empty?).join unless found

    listed = found.flat_map { |kind, items| items.map { |item| "  #{kind}: #{item}" } }
    [errors.chomp, *listed].reject(&:empty?).join("\n")
  end
  private_class_method :lint_findings

  # What the lint's +report+ finds wrong, a list by kind, or +nil+ for
  # output that is no report.
  def self.findings(report)
    JSON.parse(report).fetch("non_compliant")
  rescue JSON::ParserError
    nil
  end
  private_class_method :findings

  # The licenses that bind whoever receives a file to share what they make
  # from it alike: share-alike Creative Commons, and the GNU, Mozilla,
  # Eclipse, European Union, and similar copyleft families.
  COPYLEFT = /\A(?:CC-BY(?:-NC)?-SA|A?GPL|LGPL|MPL|EPL|EUPL|CDDL|CECILL|OSL|SSPL|MS-RL|CPAL|RPL)(?:[-+]|\z)/

  # The paths in a <tt>reuse lint --json</tt> +report+ whose license
  # expression is copyleft?.
  def self.copyleft_files(report)
    report.fetch("files").filter_map do |file|
      expressions = file.fetch("spdx_expressions").map { |expression| expression.fetch("value") }
      file.fetch("path") if expressions.any? { |expression| copyleft?(expression) }
    end
  end

  # Whether a file under the SPDX +expression+ can be had only under a
  # copyleft license: an +OR+ is copyleft when every alternative is, and an
  # +AND+ when any term is. <tt>MIT OR GPL-3.0-only</tt> can be had under
  # MIT, so it is not.
  def self.copyleft?(expression)
    tokens = expression.gsub(/\s+WITH\s+\S+/i, "").scan(/[()]|[^\s()]+/)
    any_alternative(tokens)
  end

  # The +OR+ level of an expression's +tokens+, which it consumes.
  def self.any_alternative(tokens)
    alternatives = [every_term(tokens)]
    alternatives << every_term(tokens) while tokens.first&.casecmp?("OR") && tokens.shift
    alternatives.all?
  end
  private_class_method :any_alternative

  # The +AND+ level of an expression's +tokens+, which it consumes.
  def self.every_term(tokens)
    terms = [term(tokens)]
    terms << term(tokens) while tokens.first&.casecmp?("AND") && tokens.shift
    terms.any?
  end
  private_class_method :every_term

  # A license, or a parenthesized expression, at the front of +tokens+.
  def self.term(tokens)
    token = tokens.shift.to_s
    return COPYLEFT.match?(token) unless token == "("

    any_alternative(tokens).tap { tokens.shift }
  end
  private_class_method :term

  private def verify_rb_sys(gem, spec, metadata)
    requirement = spec.runtime_dependencies.find { |dependency| dependency.name == "rb_sys" }&.requirement
    crate = metadata.fetch("packages").find { |package| package.fetch("name") == "rb-sys" }
    return unless requirement && crate
    return if requirement.satisfied_by?(Gem::Version.new(crate.fetch("version")))

    raise Failure, "#{gem.name}: Cargo.lock pins rb-sys #{crate.fetch('version')}, but the gem requires rb_sys " \
      "#{requirement}; run cargo update -p rb-sys --precise <a version that satisfies both>"
  end

  # Loads the unpacked gem's signatures as a user does, with <tt>rbs -r</tt>
  # and the gem's name, in a GEM_HOME that holds the gem and the gems it
  # declares. RBS then reads the whole sig/ the package ships, and beyond it
  # only the libraries and gems that a sig/manifest.yaml lists. The
  # repository's RBS checks can't show what that leaves out: they name the
  # libraries themselves, and skip the files the build at hand lacks
  # (FerroGem#sig_inputs). A gem with no sig/ has nothing to load.
  private def verify_signatures(gem, specs, unpacked, work)
    return unless Dir.exist?(File.join(unpacked[gem.name], "sig"))

    home = File.join(work, "signatures", gem.name)
    dependency_closure(gem.name, specs).each do |name|
      install_signatures(specs[name], unpacked[name], home) if unpacked[name]
    end
    env = UNBUNDLED.merge("GEM_HOME" => home, "GEM_PATH" => [home, *Gem.path].join(File::PATH_SEPARATOR))
    locked = Gem::Specification.find_by_name("rbs").version
    run!(env, Gem.ruby, "-S", "rbs", "_#{locked}_", "-r", gem.name, "validate", chdir: unpacked[gem.name])
    out.puts "✅ #{gem.name}: RBS loads every signature the package ships"
  end

  # Puts the unpacked gem's sig/ where <tt>rbs -r</tt> finds an installed
  # gem's: in +home+, with a specification that has no extension to build,
  # since RubyGems passes over a gem whose extension is missing.
  private def install_signatures(spec, dir, home)
    installed = File.join(home, "gems", spec.full_name)
    FileUtils.mkdir_p([installed, File.join(home, "specifications")])
    signatures = File.join(dir, "sig")
    FileUtils.cp_r(signatures, installed) if Dir.exist?(signatures)
    unbuilt = spec.dup
    unbuilt.extensions = []
    File.write(File.join(home, "specifications", "#{spec.full_name}.gemspec"), unbuilt.to_ruby_for_cache)
  end

  # Copies the repository's compiled extension into the package, with the
  # shared libraries its build put beside it, which an extension that
  # links them loads from its own folder.
  private def copy_extension(gem, dir)
    return unless gem.extension_file

    source = File.join(@root, gem.dir, gem.extension_file)
    raise Failure, "#{gem.name}: #{source} is missing; compile first" unless File.exist?(source)

    copy_with_libraries(source, File.dirname(File.join(dir, gem.extension_file)))
  end

  # Copies the extension at +source+ into +folder+, with what a gem reads
  # from the folder of its extension: the shared libraries that it links,
  # and the record of the features a library was built with
  # (LIBRARY_FEATURES), which ferro-notify_rust reads as it loads on macOS.
  private def copy_with_libraries(source, folder)
    built = File.dirname(source)
    beside = [*Dir.glob(SHARED_LIBRARIES, base: built), *Dir.children(built).grep(LIBRARY_FEATURES)]
      .map { |name| File.join(built, name) }
    FileUtils.mkdir_p(folder)
    FileUtils.cp([source, *beside].uniq, folder)
  end

  # The names of the shared libraries a build can put beside an extension.
  SHARED_LIBRARIES = "*.{so,dylib,dll}"

  # The file name of the record of the features a gem's shared library was
  # built with (gems/std/lib/ferro/std/internal/library_features.rb).
  LIBRARY_FEATURES = /\Aferro_\w+_features\z/

  # The arguments of the option set FERRO_OPTIONS chooses for +gem+, which
  # an installer gives after <tt>--</tt>; none for its default build. The
  # smoke script reads the same variable, so the build and what the script
  # expects of it agree. A set of another gem chooses nothing here.
  private def chosen_options(gem)
    labels = @env.fetch(OPTIONS, "").split(",").map(&:strip)
    gem.option_sets.slice(*labels).values.first || []
  end

  # Compiles the extension from the unpacked package as RubyGems does: its
  # extconf.rb with the options of the chosen set, if any, then make, in a
  # build directory of its own, and copies it into the package with the
  # shared libraries make put beside it. Cargo keeps the repository's target directory, so the
  # dependencies the repository compiled are reused and only the gem's own
  # crate compiles again.
  private def build_extension(gem, dir, spec, work)
    extconf = spec.extensions.first
    raise Failure, "#{gem.name}: rebuild needs an extension and an extconf.rb" unless gem.extension && extconf

    build = File.join(work, "build", gem.name)
    FileUtils.mkdir_p(build)
    env = { "RB_SYS_CARGO_PROFILE" => "release" }
    run!(env, Gem.ruby, File.join(dir, extconf), *chosen_options(gem), chdir: build)
    run!(env, ENV.fetch("MAKE", "make"), chdir: build)
    built = File.join(build, File.basename(gem.extension_file))
    raise Failure, "#{gem.name}: make built no #{File.basename(built)}" unless File.exist?(built)

    copy_with_libraries(built, File.dirname(File.join(dir, gem.extension_file)))
    out.puts "✅ #{gem.name}: the extension compiles from the package"
  end

  # Runs the require-all script, then the gem's smoke script, each in a
  # process that sees only +load_paths+ and +env+. Each runs from a file,
  # which Ruby reads as UTF-8: it reads a script given with -e in the
  # locale's encoding, and on Windows the command line passes through the
  # code page, so a smoke script's non-ASCII text would reach it mangled.
  private def smoke(gem, env:, load_paths:, dir:, mode:, allowed:, work:, ruby: Gem.ruby)
    includes = load_paths.flat_map { |path| ["-I", path] }
    context = -> (run_mode) { [dir, File.expand_path(@root), run_mode, gem.name, allowed.join(","), ours, work] }
    script = lambda do |label, source|
      File.join(work, "#{gem.name}-#{label}-#{mode}.rb").tap { |path| File.binwrite(path, source) }
    end
    run!(env, ruby, *includes, script.call("require-all", "#{REQUIRE_ALL}\n#{ISOLATED}"), *context.call("files"),
      chdir: Dir.tmpdir)
    output, errors = capture!(env, ruby, *includes, script.call("smoke", "#{gem.smoke}\n#{ISOLATED}"),
      *context.call(mode), chdir: Dir.tmpdir)
    out.puts "✅ #{gem.name}: #{output.strip}"
    out.puts errors unless errors.empty?
  end

  private def ours
    @gems.map(&:name).join(",")
  end

  # The gem and its runtime dependencies, transitively: the gems a script
  # may activate. Built packages answer for our gems; installed specs for
  # the rest.
  private def dependency_closure(name, specs)
    seen = []
    queue = [name]
    until queue.empty?
      current = queue.shift
      next if seen.include?(current)

      seen << current
      spec = specs[current] || Gem::Specification.find_all_by_name(current).max_by(&:version)
      queue.concat(spec.runtime_dependencies.map(&:name)) if spec
    end
    seen
  end

  # An environment with no Bundler, no repository load path, no D-Bus session
  # bus (Desktop::NO_BUS), and a GEM_HOME of its own. GEM_PATH keeps Ruby's own gem directory for rb_sys and the
  # bundled gems (logger); the scripts reject any gem activated from it that
  # the gem under test does not declare.
  private def isolated_env(home, ruby = Gem.ruby)
    UNBUNDLED.merge(Desktop::NO_BUS, "GEM_HOME" => home, "GEM_PATH" => [home, default_dir(ruby)].join(File::PATH_SEPARATOR))
  end

  # +ruby+'s own gem directory, which holds its bundled gems.
  private def default_dir(ruby)
    return Gem.default_dir if ruby == Gem.ruby

    capture!(UNBUNDLED.merge("GEM_HOME" => nil, "GEM_PATH" => nil), ruby, "-e", "print Gem.default_dir", chdir: Dir.tmpdir).first
  end

  # Runs +command+ and returns its standard output alone, so a caller that
  # parses it is not tripped by stderr noise such as Cargo's "Blocking
  # waiting for file lock". A failure reports both streams.
  private def run!(env, *command, chdir:)
    capture!(env, *command, chdir:).first
  end

  # Runs +command+ and returns <tt>[stdout, stderr]</tt>, raising Failure
  # with both streams if it exits non-zero.
  private def capture!(env, *command, chdir:)
    stdout, stderr, status = Open3.capture3(env, *command, chdir:)
    raise Failure, "#{command.join(' ')} failed in #{chdir}:\n#{[stdout, stderr].reject(&:empty?).join("\n")}" unless status.success?

    [stdout, stderr]
  end

  private def list(paths)
    paths.sort.map { |path| "  #{path}" }.join("\n")
  end
end
