# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "tmpdir"
require_relative "cargo_output"
require_relative "ferro_gems"
require_relative "../vendor/patched_crates"
require_relative "package_check"
require_relative "precompiled_rubies"
require_relative "system_libraries"
require_relative "windows_imports"

# Builds a gem's precompiled gem, for the platform it runs on and the Rubies
# that tasks/precompiled_rubies.yml lists there, from its source gem
# (docs/contributors/design/repository.md, "Precompiled gems").
#
# A source gem compiles its extension when it installs, which needs Rust and
# libclang. A precompiled gem carries the compiled extension instead, as
# rake-compiler's native gems do: its platform is the build's, it has no
# extension to compile, and installing it copies files and runs nothing.
# An extension runs only on the Ruby ABI it was compiled for, so the gem
# carries one for each Ruby it is built with, in a folder named for that
# Ruby's ABI (RbConfig::CONFIG["ruby_version"]) beside where the source
# gem's extension goes, as rake-compiler's fat gems keep one for each Ruby
# minor version. The ABI, not the version, names the folder: 4.1.0-preview1
# and a build of Ruby's master both report RUBY_VERSION 4.1.0, and their
# ABIs differ. Off Windows Ruby refuses an extension built for another ABI;
# on Windows it checks nothing, and an extension built on one of
# RubyInstaller's head builds failed on a later one with LoadError: 127, so
# there the folder alone keeps an extension from the wrong Ruby. In the
# extension's own place it puts a loader, a Ruby file
# of the extension's name, which the gem's <tt>require</tt> finds there
# and which requires the extension for the running Ruby's ABI (LOADER).
#
# It starts from the source gem, not the repository: it unpacks the
# package, compiles the extension there as RubyGems would, once with each
# Ruby, running extconf.rb with no options and then make and make install,
# and packs the same files with the installed extensions and the loader
# added, the license text of each license the extension's crates carry
# that the source gem lacks, and a file of those crates' copyright notices.
# So it carries exactly the source gem's files, the crate and its lockfile
# among them, and never the test hooks that the repository's own compiles
# turn on (FerroGem#test_hooks). It drops the source gem's rb_sys
# dependency, which only extconf.rb loads.
#
# A gem with no extension on the platform (FerroGem#built_on?) gets a gem for
# it all the same, with the source gem's files and no more, so that a gem
# that needs it installs there from precompiled gems alone.
#
# Each platform builds its own gem, natively, on the Rubies it is for.
class PlatformGem
  # Raised when the gem cannot be built; the message says why.
  class Failure < StandardError; end

  # What the compile leaves out of the environment, so the extension builds
  # in a directory of its own, in Cargo's release profile, as it does when
  # RubyGems installs the source gem, rather than into the repository's
  # shared target directory (Rakefile).
  COMPILE_ENV = %w[RB_SYS_CARGO_TARGET_DIR CARGO_TARGET_DIR RB_SYS_CARGO_PROFILE].to_h { |name| [name, nil] }.freeze

  # One Ruby the gem holds an extension for.
  #
  # [executable] The path of its +ruby+.
  # [abi] RbConfig::CONFIG["ruby_version"] on it, which names the folder its
  #   extension takes: 4.0.0 for every 4.0 release, 4.1.0+5 for
  #   4.1.0-preview1, whose ABI is its own (include/ruby/internal/abi.h).
  #   RubyGems keys an installed gem's extensions by the same value
  #   (Gem.ruby_api_version).
  # [version] Its version as RubyGems sees it (Gem.ruby_version).
  # [libruby] RbConfig::CONFIG["LIBRUBY_SO"] on it: on Windows, the DLL an
  #   extension compiled with it imports Ruby's C API from.
  class Ruby < Data.define(:executable, :abi, :version, :libruby)
    # The Ruby running this.
    def self.host
      new(executable: RbConfig.ruby, abi: RbConfig::CONFIG["ruby_version"], version: Gem.ruby_version,
        libruby: RbConfig::CONFIG["LIBRUBY_SO"])
    end

    # The Ruby at +executable+, as it reports itself.
    def self.of(executable)
      output, errors, status = Open3.capture3(UNBUNDLED, executable, "-e",
        'print RbConfig::CONFIG["ruby_version"], "\n", Gem.ruby_version, "\n", RbConfig::CONFIG["LIBRUBY_SO"]')
      raise Failure, "#{executable} did not run:\n#{errors}" unless status.success?

      abi, version, libruby = output.split("\n")
      new(executable:, abi:, version: Gem::Version.new(version), libruby:)
    end

    # The Rubies this one serves, as RubyGems compares them: a release's
    # teeny versions keep its ABI, so 4.1.2 serves every 4.1, below the next
    # minor's previews, as rake-compiler bounds its native gems. A preview
    # or a build of Ruby's master has an ABI of its own, and is served with
    # every prerelease of its release, and not the release
    # (PlatformGem#required_ruby_version says why). The lower bound, and the
    # upper, which it is below.
    def served
      if version.prerelease?
        [Gem::Version.new("#{version.release}.a"), version.release]
      else
        major, minor = version.segments
        [Gem::Version.new("#{major}.#{minor}"), Gem::Version.new("#{major}.#{minor + 1}.dev")]
      end
    end
  end

  # What Bundler and the repository put in a child's environment, and the
  # gem folders Bundler hands it, which belong to the Ruby running the
  # build, so that each Ruby that compiles the extension sees only itself.
  UNBUNDLED = PackageCheck::UNBUNDLED.merge("GEM_HOME" => nil, "GEM_PATH" => nil).freeze

  # Builds the source gem of the gem in +dir+ (relative to +root+) into
  # +work+ and returns its path. With a +ref+, it builds that commit's
  # sources, from a clean checkout of it under <tt>tmp/native/</tt> (the
  # gemspec lists its files with git), so a released version's precompiled
  # gems hold exactly its tag's files; without one, the working tree's.
  # The checkout's patched crates are written into the gem first, as the
  # gemspec packages them (PatchedCrates).
  def self.source_gem(root:, dir:, gemspec:, work:, ref: nil)
    output = File.join(File.expand_path(work), "#{File.basename(gemspec, '.gemspec')}.gem")
    build = lambda do |checkout|
      begin
        PatchedCrates.new(root: checkout).write(File.join(checkout, dir))
      rescue PatchedCrates::Failure => e
        raise Failure, e.message
      end
      _, errors, status = Open3.capture3(PackageCheck::UNBUNDLED, Gem.ruby, "-S", "gem", "build", gemspec, "--output",
        output, chdir: File.join(checkout, dir))
      raise Failure, "gem build #{gemspec} failed in #{File.join(checkout, dir)}:\n#{errors}" unless status.success?
    end
    ref ? in_checkout_of(root, ref, &build) : build.call(root)
    output
  end

  # Yields a clean checkout of +ref+ under <tt>tmp/native/</tt>, and removes
  # it afterwards.
  def self.in_checkout_of(root, ref)
    checkout = File.join(root, "tmp", "native", ref.tr("/", "-"))
    git = lambda do |*arguments|
      output, status = Open3.capture2e("git", *arguments, chdir: root)
      raise Failure, "git #{arguments.join(' ')} failed:\n#{output}" unless status.success?
    end
    if File.exist?(checkout)
      Open3.capture2e("git", "worktree", "remove", "--force", checkout, chdir: root)
      FileUtils.rm_rf(checkout)
      git.call("worktree", "prune")
    end
    FileUtils.mkdir_p(File.dirname(checkout))
    git.call("worktree", "add", "--quiet", "--detach", checkout, "#{ref}^{commit}")
    begin
      yield checkout
    ensure
      git.call("worktree", "remove", "--force", checkout)
    end
  end

  # [source] The source gem's package.
  # [extension] The compiled extension's path inside the gem, without its
  #   file extension (FerroGem#extension), or +nil+ for a gem that has none
  #   on this platform.
  # [platform] The Gem::Platform the extension is built for.
  # [host_os] RbConfig's +host_os+, which says which C library a Linux Ruby
  #   runs on.
  # [rubies] The Rubies (Ruby) to compile the extension with, one for each
  #   ABI: the Ruby running this, by default.
  # [dlext] The extension's file extension.
  # [reuse] Whether the build checks that the gem's own files are REUSE-compliant and
  #   permissively licensed (PackageCheck.verify_own_licensing), as the
  #   source gem's are checked (PackageCheck::Target#reuse). False by default.
  # [cargo_target] A folder to keep Cargo's output in, for the gems built
  #   after this one and for later builds, or +nil+ for a folder of each
  #   compile's own, which is what RubyGems does. Each Ruby's compile gets a
  #   folder below it named for the Ruby's ABI, which every gem built into
  #   it shares (#cargo_target_for).
  # [out] Where the compile's output goes.
  # [system_dir] Windows' system folder, which holds the DLLs Windows
  #   provides (#verify_imports).
  # [imports] What lists the DLLs a Windows extension imports: anything that
  #   answers +of+ with the names in the table of the file at a path, as
  #   WindowsImports does, which is the default. A test whose fixture
  #   extension is no DLL gives it a list of its own.
  # [rust_doc] The documentation folder of the Rust toolchain that compiles,
  #   whose notices for Rust's standard library a gem that carries the
  #   library carries too (#add_rust_notices); +nil+ asks rustc for it.
  # [dependencies] The precompiled gems, for this platform and these Rubies,
  #   of the gems the gem needs (FerroGem#needs), as PlatformGem.needed finds
  #   them: ferro-rb_sys's extension builds with ferro-std's toolchain and
  #   imports the std that ferro-std's gem carries. Each Ruby's compile finds
  #   them installed, as RubyGems installs a gem's dependencies before it
  #   compiles the gem, and the extension may import the shared libraries
  #   they carry (#verify_imports). None by default.
  # [system_libraries] What writes the section of NOTICES for the libraries of
  #   the system that a Linux extension links (SystemLibraries), or +nil+ for
  #   a gem whose notices don't list them.
  def initialize(source:, extension:, platform: Gem::Platform.local, host_os: RbConfig::CONFIG["host_os"],
    rubies: [Ruby.host], dlext: RbConfig::CONFIG["DLEXT"], reuse: false, cargo_target: nil, out: $stdout,
    system_dir: File.join(ENV.fetch("SystemRoot", "C:/Windows"), "System32"), imports: WindowsImports, rust_doc: nil,
    dependencies: [], system_libraries: nil
  )
    abis = rubies.map(&:abi)
    raise Failure, "two Rubies to build with have ABI #{abis.find { |abi| abis.count(abi) > 1 }}" if abis.uniq.size < abis.size

    @source = source
    @extension = extension
    @platform = platform
    @host_os = host_os
    @rubies = rubies
    @dlext = dlext
    @reuse = reuse
    @cargo_target = cargo_target
    @out = out
    @system_dir = system_dir
    @imports = imports
    @rust_doc = rust_doc
    @dependencies = dependencies
    @system_libraries = system_libraries
    @beside = Hash.new { |hash, abi| hash[abi] = [] }
  end

  # The precompiled gems for +platform+ in +folder+ that the gem +spec+
  # describes depends on at an exact version, and those they depend on in
  # turn, each before the gems that depend on it: what RubyGems installs
  # before the gem, and so what PlatformGem#build and
  # PackageCheck#precompiled install with it. A Ferro gem requires each gem
  # it needs at an exact version (docs/contributors/adr/008.md). A
  # dependency on a range of versions, such as a source gem's on rb_sys, is
  # left to RubyGems. Raises Failure when +folder+ lacks one.
  def self.needed(spec, folder, platform)
    FerroGem.needed_first(:gem) { |file| needed_files((file == :gem) ? spec : Gem::Package.new(file).spec, folder, platform) } - [:gem]
  end

  # The precompiled gem for +platform+ in +folder+ of each gem that the gem
  # +spec+ describes itself depends on at an exact version.
  def self.needed_files(spec, folder, platform)
    spec.runtime_dependencies.select { |dependency| dependency.requirement.exact? }.map do |dependency|
      version = dependency.requirement.requirements.first.last
      file = File.join(folder, "#{dependency.name}-#{version}-#{platform}.gem")
      next file if File.file?(file)

      raise Failure, "#{spec.name} #{spec.version} depends on #{dependency.name} #{version}, and #{folder} holds no " \
        "#{File.basename(file)}"
    end
  end
  private_class_method :needed_files

  # The gem's platform. A Mac's has no darwin version: RubyGems installs an
  # <tt>arm64-darwin-24</tt> gem only on a Ruby that reports exactly darwin
  # 24, which names the macOS that built the gem, not one the extension needs.
  # A Linux one names its C library: RubyGems matches a plain
  # <tt>x86_64-linux</tt> gem on musl too, where an extension built against
  # glibc does not load.
  def platform
    PrecompiledRubies.platform(@platform, @host_os)
  end

  # The ABIs of the Rubies the gem holds an extension for.
  def abis
    @rubies.map(&:abi)
  end

  # The gem's Ruby requirement: the source gem's, narrowed to the Rubies
  # the extensions can be offered to, from the lowest that one of them
  # serves to below the highest (Ruby#served).
  #
  # A preview or a build of Ruby's master has an ABI of its own
  # (include/ruby/internal/abi.h), and off Windows Ruby refuses an
  # extension built for another (dln.c, dln_load_and_init). A gem built on
  # one still admits every prerelease of its release, 4.1.0.dev and
  # 4.1.0.preview1 alike, and not the release: Bundler writes a platform's
  # gem into a lockfile only when the Ruby that locks satisfies the gem's
  # requirement, so gems that each required their own prerelease could
  # never share one lockfile, and an app locked on a Mac would compile on
  # Windows. A Ruby inside the range that the gem holds no extension for,
  # such as a later preview, installs the gem, and its loader raises
  # LoadError (LOADER), which says to install from source. A gem with no
  # extension runs on every Ruby its source gem does.
  def required_ruby_version(source = source_spec.required_ruby_version)
    return source unless @extension

    served = @rubies.map(&:served)
    narrowed = [">= #{served.map(&:first).min}", "< #{served.map(&:last).max}"]
    Gem::Requirement.new(*source.requirements.map { |op, version| "#{op} #{version}" }, *narrowed)
  end

  # The gem's specification: the source gem's, for this platform and its
  # Rubies, with the compiled extensions, their loader, the license texts
  # in +notices+, and nothing to compile.
  def spec(notices = [])
    source_spec.dup.tap do |spec|
      spec.platform = platform
      spec.required_ruby_version = required_ruby_version(spec.required_ruby_version)
      spec.extensions = []
      spec.files = (spec.files + extension_files + [*(loader_file if @extension)] + notices).uniq
      spec.dependencies.reject! { |dependency| dependency.name == "rb_sys" }
    end
  end

  # Compiles the extension from the source gem and builds the precompiled
  # gem into +dir+, returning its path. A warning the compile prints, as
  # the gate's compile fails on one, or RubyGems prints, such as for a file
  # the gem lacks, fails the build.
  def build(dir)
    Dir.mktmpdir("ferro-native") do |work|
      unpacked = File.join(work, "gem")
      Gem::Package.new(@source).extract_files(unpacked)
      next package(unpacked, dir).tap { |built| verify_licensing(built, work) } unless @extension

      @rubies.each { |ruby| compile(unpacked, File.join(work, "build", ruby.abi), ruby) }
      File.write(File.join(unpacked, loader_file), loader)
      package(unpacked, dir, add_notices(unpacked)).tap { |built| verify_licensing(built, work) }
    end
  end

  # The file, at the gem's root, that lists what each crate the extension
  # links asks to travel with a binary (see PlatformGem.notices). Nokogiri's
  # precompiled gems name theirs the same.
  NOTICES = PackageCheck::DEPENDENCY_NOTICES

  # The files of a package that hold its copyright notices, NOTICE text,
  # and patent license, which a binary distribution passes on (MIT and the
  # BSD licenses: the copyright notice; Apache-2.0, section 4(d): the
  # NOTICE file; the Alliance for Open Media Patent License 1.0, section
  # 1.2.1: its own text, which rav1e holds in PATENTS).
  NOTICE_FILES = /\A(LICEN[CS]E|COPYING|COPYRIGHT|NOTICE|PATENTS|UNLICENSE)/i

  # The files of NOTICE_FILES that the notices quote whole.
  QUOTED_FILES = /\A(NOTICE|PATENTS)/i

  # The folders of a package whose files are not part of the code it links.
  UNLINKED_FOLDERS = %w[tests test benches examples fuzz target].freeze

  # The extensions of source files, which a file named like "licenses.rs" is.
  SOURCE_EXTENSIONS = /\A\.(rs|rb|c|h|cc|cpp|py|js|json|toml|lock|yml|yaml)\z/i

  # A copyright line: it begins with "Copyright" or the symbol, as a holder's
  # notice does, not with the license's own talk of "copyright notice" or
  # "copyright license", and it is no placeholder from a license's appendix
  # ("Copyright [yyyy] [name of copyright owner]").
  COPYRIGHT_LINE = /\A(Copyright\b(?!\s+(notice|license|owner|holder|and|in|of)\b)|\u00a9)(?!.*(yyyy|<year>|\[year\]))/

  # The licenses a compiled extension carries that +shipped+, the SPDX
  # identifiers of the source gem's license texts, lacks: a Hash of each
  # identifier to the packages (from <tt>cargo metadata</tt>'s +metadata+)
  # that carry it, one of whose license files holds its text.
  #
  # A source gem holds only its own code, so it ships the texts of its own
  # licenses. Its compiled extension also holds the code of every crate
  # the extension links, each under its own license, and a binary
  # distribution of most of them must carry their text: ferro-url's links
  # ICU4X's crates, under Unicode-3.0. Those crates are the normal
  # dependencies reachable from the extension's crate at +manifest+, less
  # proc macros, which run in the compiler, and what only they reach. A
  # crate under "A OR B" needs nothing when either text ships; one under
  # "A AND B" needs both.
  def self.missing_licenses(metadata, manifest, shipped)
    linked_packages(metadata, manifest).each_with_object({}) do |package, missing|
      license_terms(package["license"].to_s).each do |alternatives|
        next if alternatives.intersect?(shipped)

        (missing[alternatives.first] ||= []) << package
      end
    end
  end

  # The notices file's text for the crates the extension at +manifest+
  # links: for each, in name order, its name, version, license expression,
  # authors, and repository from +metadata+, and what its package holds:
  # the copyright lines of its LICENSE, COPYING, and COPYRIGHT files, and
  # the whole of its NOTICE and PATENTS files and of the license files it
  # holds below its top level (extra_license_files), quoted and never
  # supplied. A crate whose
  # package holds no copyright line says so.
  def self.notices(metadata, manifest)
    packages = linked_packages(metadata, manifest).sort_by { |package| [package["name"], package["version"]] }
    sections = packages.map { |package| notice_section(package) }
    intro = "This gem's compiled extension links the #{packages.size} crates below. Each is listed with the " \
      "license it declares and the copyright notices, NOTICE files, and PATENTS files its package holds, quoted as " \
      "they are there."
    ["# Third-party notices", intro, *sections].join("\n\n") << "\n"
  end

  # The packages the extension at +manifest+ links, from +metadata+.
  def self.linked_packages(metadata, manifest)
    packages = metadata.fetch("packages").to_h { |package| [package["id"], package] }
    nodes = metadata.fetch("resolve").fetch("nodes").to_h { |node| [node["id"], node] }
    root = packages.values.find { |package| real_path(package["manifest_path"]) == real_path(manifest) }
    raise Failure, "cargo metadata names no package at #{manifest}" unless root

    linked(root["id"], packages, nodes).map { |id| packages.fetch(id) }
  end

  # One crate's section of the notices file.
  def self.notice_section(package)
    lines = ["## #{package['name']} #{package['version']}", ""]
    lines << "License: #{package['license'] || package['license_file'] || 'none declared'}"
    authors = Array(package["authors"])
    lines << "Authors: #{authors.join(', ')}" unless authors.empty?
    lines << "Repository: #{package['repository']}" if package["repository"]
    dir = File.dirname(package["manifest_path"])
    held = Dir.children(dir).sort.grep(NOTICE_FILES).select { |name| File.file?(File.join(dir, name)) }
    notices, others = held.partition { |name| name.match?(QUOTED_FILES) }
    copyrights = others.flat_map do |name|
      File.read(File.join(dir, name), encoding: "UTF-8").scrub.lines.map(&:strip).grep(COPYRIGHT_LINE).map do |line|
        [name, line]
      end
    end.uniq(&:last)
    lines << "" << "No copyright notice is in the package's license files." if copyrights.empty?
    copyrights.group_by(&:first).each do |name, found|
      lines << "" << "Copyright notices, from #{name}:" << "" << found.map { |_, line| "- #{line}" }
    end
    (notices + extra_license_files(dir, notices)).each do |name|
      text = File.read(File.join(dir, name), encoding: "UTF-8").scrub.strip
      fence = "`" * [3, text.scan(/`+/).map(&:size).max.to_i + 1].max
      lines << "" << "#{name}:" << "" << "#{fence}text" << text << fence
    end
    lines.join("\n")
  end
  private_class_method :notice_section

  # The license files a package at +dir+ holds below its top level, as paths
  # relative to +dir+, in name order: a LICENSE, COPYING, UNLICENSE,
  # NOTICE, or PATENTS file in a folder of its own (a crate's <tt>third-party/</tt>,
  # <tt>LICENSES/</tt>, or the folder of code it vendors), and any file its
  # top-level +notices+ name by its path. Its top-level files are covered by
  # its license expression and its copyright lines, but a crate under MIT
  # that takes some code under Apache-2.0 (usage-lib's NOTICE says so for
  # kdl, heck, and shell-words) holds that license's text only here, and a
  # binary distribution of that code must carry it. Folders of tests,
  # benchmarks, and examples are not linked, so their files are left out, as
  # are hidden ones.
  def self.extra_license_files(dir, notices)
    found = Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).select do |path|
      parts = path.split("/")
      parts.size > 1 && File.file?(File.join(dir, path)) && parts.none? { |part| part.start_with?(".") } &&
        parts[0..-2].none? { |part| UNLINKED_FOLDERS.include?(part) } && parts.last.match?(NOTICE_FILES) &&
        !File.extname(path).match?(SOURCE_EXTENSIONS)
    end
    named = notices.flat_map do |name|
      File.read(File.join(dir, name), encoding: "UTF-8").scrub.scan(%r{[\w.][\w./-]*}).select do |token|
        token.include?("/") && File.file?(File.join(dir, token)) && !token.start_with?("../")
      end
    end
    (found + named).uniq.sort
  end
  private_class_method :extra_license_files

  # <tt>cargo metadata</tt>, parsed, for the crate in +dir+, from its
  # lockfile and the crates Cargo has already downloaded, narrowed to the
  # crates the build compiles. It covers the platform the extension is built
  # for (CARGO_BUILD_TARGET, else the host's), since the extension links no
  # other platform's crates. Cargo downloads only the crates a build
  # compiles, so without that its metadata asks for crates only another
  # platform builds (a Windows-only dependency, on a runner with an empty
  # registry cache) and fails offline.
  #
  # The metadata alone overstates what is linked: its graph keeps a crate
  # that only a weak feature names (ferro-url's url keeps serde through
  # "serde?/std"), which Cargo does not compile. The build compiles what
  # <tt>cargo tree --edges normal</tt> lists, so the result holds the
  # packages and edges among those and no others.
  def self.cargo_metadata(dir)
    target = ENV.fetch("CARGO_BUILD_TARGET", "").then { |name| name.empty? ? host_target(dir) : name }
    output, errors, status = Open3.capture3(COMPILE_ENV, "cargo", "metadata", "--format-version", "1", "--locked",
      "--offline", "--filter-platform", target, chdir: dir)
    raise Failure, "cargo metadata failed in #{dir}:\n#{errors}" unless status.success?

    compiled = compiled_crates(dir, target)
    metadata = JSON.parse(output)
    kept = metadata.fetch("packages").select { |package| compiled.include?([package["name"], package["version"]]) }
    ids = kept.to_h { |package| [package["id"], true] }
    nodes = metadata.fetch("resolve").fetch("nodes").select { |node| ids[node["id"]] }
    nodes.each { |node| node["deps"] = node.fetch("deps").select { |dep| ids[dep["pkg"]] } }
    metadata.merge("packages" => kept, "resolve" => metadata.fetch("resolve").merge("nodes" => nodes))
  end

  # The name and version of each package <tt>cargo tree --edges normal</tt>
  # lists for +target+ in +dir+: what a build of the crate there compiles,
  # proc macros among it, and no build dependency or dev dependency.
  def self.compiled_crates(dir, target)
    output, errors, status = Open3.capture3(COMPILE_ENV, "cargo", "tree", "--locked", "--offline", "--target", target,
      "--edges", "normal", "--prefix", "none", "--format", "{p}", chdir: dir)
    raise Failure, "cargo tree failed in #{dir}:\n#{errors}" unless status.success?

    output.lines.filter_map { |line| line.match(/\A(\S+) v(\S+)/)&.captures }.uniq
  end
  private_class_method :compiled_crates

  # The target triple rustc builds for by default, from <tt>rustc -vV</tt>.
  def self.host_target(dir)
    output, errors, status = Open3.capture3("rustc", "-vV", chdir: dir)
    raise Failure, "rustc -vV failed in #{dir}:\n#{errors}" unless status.success?

    output[/^host: (\S+)$/, 1] or raise Failure, "rustc -vV names no host in:\n#{output}"
  end

  # +path+ with its symlinks resolved, since Cargo reports the resolved
  # path (macOS's temporary folders are under /var, a link to /private/var)
  # of a manifest the caller named by the unresolved one.
  def self.real_path(path)
    File.realpath(path)
  rescue SystemCallError
    File.expand_path(path)
  end
  private_class_method :real_path

  # The ids of the packages the extension's crate links, itself excluded.
  def self.linked(root, packages, nodes)
    seen = { root => true }
    queue = [root]
    until queue.empty?
      nodes.fetch(queue.shift).fetch("deps").each do |dep|
        id = dep["pkg"]
        next if seen[id] || dep["dep_kinds"].none? { |kind| kind["kind"].nil? }
        next if packages.fetch(id)["targets"].any? { |target| target["kind"].include?("proc-macro") }

        seen[id] = true
        queue << id
      end
    end
    seen.keys - [root]
  end
  private_class_method :linked

  # An SPDX expression as the terms all of which apply, each the licenses
  # any one of which will do. Cargo's old "MIT/Apache-2.0" is an OR.
  def self.license_terms(expression)
    expression.split(/\s+AND\s+/).map do |term|
      term.delete("()").split(%r{\s+OR\s+|/}).map(&:strip).reject(&:empty?)
    end.reject(&:empty?)
  end
  private_class_method :license_terms

  # The first of +packages+ whose own files hold the text of +license+, and
  # that text. A crate that ships none is passed over for the next under the
  # same license, so only when none ships it does the build fail.
  def self.license_source(packages, license)
    failures = []
    packages.each do |package|
      return [package, license_text(package, license)]
    rescue Failure => e
      failures << e.message
    end
    raise Failure, failures.join("\n")
  end

  # The text of +license+ in +package+: its license_file, or a LICENSE file
  # beside its manifest. A file named for the license's short name, the
  # identifier up to its first hyphen in capitals, is the one Rust's API
  # guidelines name for each text of a dual-licensed crate (C-PERMISSIVE):
  # LICENSE-APACHE for Apache-2.0 and LICENSE-MIT for MIT.
  def self.license_text(package, license)
    dir = File.dirname(package["manifest_path"])
    short = "LICENSE-#{license.split('-').first.upcase}"
    candidates = [
      package["license_file"],
      "LICENSE-#{license}",
      "LICENSE-#{license}.txt",
      short,
      "#{short}.txt",
      "LICENSE",
      "LICENSE.txt",
      "LICENSE.md",
      # The Unlicense's text is in a file of its own name.
      ("UNLICENSE" if license == "Unlicense"),
].compact
    path = candidates.map { |name| File.expand_path(name, dir) }.find { |file| File.file?(file) }
    raise Failure, "#{package['name']} #{package['version']} has no license file for #{license} in #{dir}" unless path

    File.read(path)
  end

  # The path inside the gem of the extension compiled for +abi+: in a folder
  # named for it, beside where the source gem's extension goes.
  def compiled(abi)
    "#{File.dirname(@extension)}/#{abi}/#{File.basename(@extension)}.#{@dlext}"
  end

  # The paths inside the gem of the shared libraries make install put beside
  # the extension compiled for +abi+, and of the record of their features,
  # which the gem carries beside it there: ferro-std's extension loads Rust's
  # standard library from its own folder, and a gem that uses ferro-kdl's
  # library reads the record of its features
  # (gems/std/docs/contributors/design.md).
  def beside(abi)
    @beside[abi].map { |name| "#{File.dirname(compiled(abi))}/#{name}" }
  end

  # The paths inside the gem of what the build compiled: each Ruby ABI's
  # extension and the libraries beside it, and none without an extension.
  def extension_files
    return [] unless @extension

    abis.flat_map { |abi| [compiled(abi), *beside(abi)] }
  end

  # The names of shared libraries, which make install may put beside an
  # extension.
  SHARED_LIBRARY = /\.(so|dylib|dll)\z/

  # The file name of the record of the features a gem's shared library was
  # built with (gems/std/lib/ferro/std/internal/library_features.rb).
  LIBRARY_FEATURES = /\Aferro_\w+_features\z/

  # The file name of Rust's standard library as a shared library.
  RUST_STD = /\A(lib)?std-\h+\.(so|dylib|dll)\z/

  # Rust's notices for its standard library, which rustc's component
  # installs in a toolchain's documentation folder, and the name a gem that
  # carries the library gives them, at its root beside NOTICES.
  RUST_NOTICES = PackageCheck::RUST_NOTICES

  # The license texts of the parts of Rust's standard library that Rust's
  # own license, Apache-2.0 or MIT, doesn't cover, as its notices name
  # them: Unicode's tables in core, and compiler-builtins' code from LLVM.
  RUST_LICENSES = %w[Unicode-3.0 LLVM-exception].freeze

  # The loader's path inside the gem: the extension's, as a Ruby file, so
  # that the gem's <tt>require</tt> of its extension finds it.
  def loader_file
    "#{@extension}.rb"
  end

  # The copyright of the loader's text (LOADER).
  LOADER_COPYRIGHT = "2026 setdef <kerrick@setdef.com>"

  # SPDX-SnippetBegin
  # SPDX-License-Identifier: MIT-0
  # SPDX-SnippetCopyrightText: 2026 setdef <kerrick@setdef.com>
  # SPDX-SnippetComment: The loader every precompiled gem carries, under
  #   the gem's license, which MIT-0 lets it take.
  #
  # REUSE-IgnoreStart
  #
  # The loader: the Ruby file the gem's require of its extension finds,
  # which requires the extension compiled for the running Ruby's ABI, or,
  # where the gem holds none, raises LoadError, the error Ruby raises for an
  # extension it cannot load, saying to install from source with Bundler: an
  # installed precompiled gem still loads after gem install of the source gem
  # (setdef/Ferro#538).
  # Its license is the gem's own files', and its copyright LOADER_COPYRIGHT.
  LOADER = <<~'TEMPLATE'
    # frozen_string_literal: true

    #--
    # SPDX-FileCopyrightText: %<copyright>s
    # SPDX-License-Identifier: %<license>s
    #++

    # This gem holds its extension compiled for each Ruby ABI below, in a
    # folder named for it. Each Ruby loads the one for its own ABI.
    abis = %<abis>s
    abi = RbConfig::CONFIG["ruby_version"]
    unless abis.include?(abi)
      raise LoadError, "%<gem>s for %<platform>s has its extension compiled for the Ruby ABIs " \
        "#{abis.join(", ")}, and this Ruby's ABI (RbConfig::CONFIG[\"ruby_version\"]) is #{abi}. " \
        "Install from source with Bundler, which compiles the extension for this Ruby, " \
        "as \"Installation\" in the README at %<homepage>s shows."
    end
    require "%<feature>s/#{abi}/%<base>s"
  TEMPLATE
  # REUSE-IgnoreEnd
  #
  # SPDX-SnippetEnd

  # The loader's text for this gem.
  def loader
    spec = source_spec
    format(LOADER, copyright: LOADER_COPYRIGHT, license: spec.licenses.join(" OR "), abis: "%w[#{abis.join(' ')}]",
      gem: "#{spec.name} #{spec.version}", platform:, homepage: spec.homepage,
      feature: File.dirname(@extension).delete_prefix("#{spec.raw_require_paths.first}/"), base: File.basename(@extension))
  end

  # Runs the source gem's extconf.rb with no options in +build+, then make
  # and make install, as RubyGems runs them when it installs the source gem
  # (Ruby 4.0.9's rubygems/ext/builder.rb:24-72): make install with an
  # empty DESTDIR, and sitearchdir and sitelibdir naming a folder of its
  # own. Then it puts the installed extension where the gem loads it. The
  # install step is part of the build: rb_sys's install-so rule sets a Mac
  # extension's install name to its file name with install_name_tool
  # (rb_sys 0.9.130 mkmf.rb:139-143, :289-302), which otherwise stays the
  # path Cargo linked it at, in this build's temporary folder.
  # RubyGems' make clean first has nothing to clean in a new folder.
  #
  # Each +ruby+ runs extconf.rb with no gem but rb_sys on its load path, the
  # bundle's, which extconf.rb requires, and none of Bundler's environment,
  # since the bundle is the Ruby running the build's.
  private def compile(unpacked, build, ruby)
    extconf = source_spec.extensions.first or raise Failure, "#{source_spec.full_name} has no extension to compile"
    FileUtils.mkdir_p(build)
    site = File.join(build, "site")
    make = ENV.fetch("MAKE", "make")
    @out.puts "Compiling the extension with Ruby #{ruby.version} (#{ruby.abi}), #{ruby.executable}"
    env = cargo_target_for(ruby).merge(install_dependencies(build, ruby))
    run!(ruby.executable, *rb_sys_load_path, File.join(unpacked, extconf), chdir: build, env:)
    run!(make, chdir: build, env:)
    run!(make, "DESTDIR=", "sitearchdir=#{site}", "sitelibdir=#{site}", "install", chdir: build, env:)
    installed = File.join(site, loaded)
    raise Failure, "make install put no #{loaded} in #{site}" unless File.file?(installed)

    folder = File.dirname(installed)
    @beside[ruby.abi] = Dir.children(folder).sort.select do |name|
      name.match?(Regexp.union(SHARED_LIBRARY, LIBRARY_FEATURES)) && name != File.basename(installed)
    end
    libraries = @beside[ruby.abi].grep(SHARED_LIBRARY)
    provided = libraries + dependency_libraries(ruby.abi)
    [installed, *libraries.map { |name| File.join(folder, name) }].each do |file|
      verify_imports(file, ruby, provided)
    end
    FileUtils.mkdir_p(File.dirname(File.join(unpacked, compiled(ruby.abi))))
    FileUtils.cp(installed, File.join(unpacked, compiled(ruby.abi)))
    @beside[ruby.abi].zip(beside(ruby.abi)).each { |name, path| FileUtils.cp(File.join(folder, name), File.join(unpacked, path)) }
  end

  # Fails the build when the Windows extension at +file+, compiled with
  # +ruby+, imports a DLL that neither Windows nor that Ruby provides.
  # Windows refuses to load an extension when it finds no DLL of a name the
  # extension imports. The build's computer has MSYS2's DLLs, so such an
  # extension loads there, in the delivery check too, and fails on a
  # computer without them: Rust 1.99's ARM64 MinGW target imported
  # libunwind.dll, which only MSYS2 has (setdef/Ferro#389).
  #
  # Windows provides the DLLs in its system folder, and the API sets, whose
  # names begin with "api-ms-win-" and which its loader maps to DLLs of its
  # own; the "ext-ms-" API sets are left out, since not every edition of
  # Windows has them. Ruby provides its own DLL, Ruby#libruby. +carried+
  # names the rest: the DLLs the gem carries beside the extension, which are
  # held to the same rule, and those the precompiled gems it depends on
  # carry, which their own builds held to it.
  private def verify_imports(file, ruby, carried = [])
    return unless platform.os == "mingw"

    missing = @imports.of(file).reject do |dll|
      dll.casecmp?(ruby.libruby) || dll.downcase.start_with?("api-ms-win-") || File.file?(File.join(@system_dir, dll)) ||
        carried.any? { |name| name.casecmp?(dll) }
    end
    return if missing.empty?

    shown = (File.basename(file) == File.basename(loaded)) ? loaded : "#{File.dirname(loaded)}/#{File.basename(file)}"
    raise Failure, "#{shown}, compiled with Ruby #{ruby.version}, imports #{missing.join(', ')}, which neither " \
      "Windows (#{@system_dir}) nor Ruby (#{ruby.libruby}) provides, so it loads only on a computer that has them"
  rescue WindowsImports::Failure => e
    raise Failure, e.message
  end

  # Installs the precompiled gems the gem depends on (+dependencies+) with
  # +ruby+, into a gem folder below +build+, and returns the environment in
  # which extconf.rb finds them there, as RubyGems runs it with the gem
  # folder it installs into; none when the gem depends on none. The list
  # holds every gem they depend on in turn (PlatformGem.needed), so RubyGems
  # looks for no other.
  private def install_dependencies(build, ruby)
    return {} if @dependencies.empty?

    home = File.join(build, "dependencies")
    run!(ruby.executable, "-S", "gem", "install", "--local", "--no-document", "--ignore-dependencies", "--install-dir", home,
      *@dependencies.map { |file| File.expand_path(file) }, chdir: build)
    { "GEM_HOME" => home, "GEM_PATH" => home }
  end

  # The names of the shared libraries that the precompiled gems the gem
  # depends on carry beside their extensions for +abi+: ferro-std's carries
  # std's.
  private def dependency_libraries(abi)
    @dependencies.flat_map do |file|
      Gem::Package.new(file).spec.files.filter_map do |path|
        File.basename(path) if File.basename(File.dirname(path)) == abi && path.match?(SHARED_LIBRARY)
      end
    end
  end

  # The environment that points a compile of +ruby+ at its own folder for
  # Cargo's output, or none when the build keeps no output. extconf.rb and
  # rb_sys's Makefile both read RB_SYS_CARGO_TARGET_DIR, which stands in for
  # the ./target they build in otherwise.
  #
  # The folder is the Ruby's alone because rb-sys's build script binds the
  # headers of the Ruby that compiles, so what Cargo built for one Ruby is
  # not what another needs. Every gem shares it: a gem on another gem's
  # shared library builds that library's crates, and those below them, at
  # the owning gem's versions, features, and profile, so Cargo finds them
  # already compiled by the gem built before it, where a folder of each
  # gem's own would compile rb-sys, bindgen, and the rest once per gem.
  # Cargo keeps two versions of a crate, or one built with other features,
  # apart in one folder, so gems whose lockfiles differ share it safely.
  # The ABI's "+" becomes "-", since Ruby 4.1's previews name theirs
  # 4.1.0+5 and the folder's name reaches build scripts' paths and Windows'
  # tools.
  private def cargo_target_for(ruby)
    return {} unless @cargo_target

    { "RB_SYS_CARGO_TARGET_DIR" => File.join(@cargo_target, ruby.abi.tr("^A-Za-z0-9.", "-")) }
  end

  # The extension's path below the gem's require path, where make install
  # puts it under sitearchdir. The raw require paths, since a gem with an
  # extension lists its extension folder first in +require_paths+.
  private def loaded
    "#{@extension}.#{@dlext}".delete_prefix("#{source_spec.raw_require_paths.first}/")
  end

  # The arguments that put the bundle's rb_sys on a Ruby's load path.
  private def rb_sys_load_path
    Gem::Specification.find_by_name("rb_sys").full_require_paths.flat_map { |path| ["-I", path] }
  rescue Gem::MissingSpecError
    []
  end

  # Writes the text of each license the extension needs and the source
  # gem lacks into its LICENSES folder, and the notices of the crates it
  # links (NOTICES), and returns the files it wrote. A
  # gem whose extension has no Cargo manifest beside its extconf.rb needs
  # none.
  private def add_notices(unpacked)
    shipped = source_spec.files.grep(%r{\ALICENSES/.+\.txt\z}).map { |file| File.basename(file, ".txt") }
    manifest = File.join(unpacked, File.dirname(source_spec.extensions.first), "Cargo.toml")
    licenses, text = File.file?(manifest) ? add_crate_notices(unpacked, manifest, shipped) : [[], nil]
    rust = add_rust_notices(unpacked, shipped + licenses.map { |file| File.basename(file, ".txt") })
    return licenses if text.nil? && rust.empty? && !system_libraries?

    text ||= +"# Third-party notices\n"
    text << rust_notices_section unless rust.empty?
    text << system_libraries_section(unpacked)
    File.write(File.join(unpacked, NOTICES), text)
    licenses + rust + [NOTICES]
  end

  private def system_libraries?
    !@system_libraries.nil? && platform.os == "linux"
  end

  # The section of NOTICES for the libraries of the system that the compiled
  # extensions of +unpacked+ and the libraries beside them link, or "" where
  # the gem lists none.
  private def system_libraries_section(unpacked)
    return "" unless system_libraries?

    carried = abis.flat_map { |abi| @beside[abi] + dependency_libraries(abi) }
    @system_libraries.section(extension_files.map { |path| File.join(unpacked, path) }, carried)
  rescue SystemLibraries::Failure => e
    raise Failure, e.message
  end

  # Writes the license texts the crates the extension at +manifest+ links
  # need and +shipped+ lacks, and returns their files and the text of
  # NOTICES for those crates, or +nil+ where it links none, as ferro-std's
  # links nothing but std.
  private def add_crate_notices(unpacked, manifest, shipped)
    metadata = self.class.cargo_metadata(File.dirname(manifest))
    return [[], nil] if self.class.linked_packages(metadata, manifest).empty?

    licenses = self.class.missing_licenses(metadata, manifest, shipped).map do |license, crates|
      crate, text = self.class.license_source(crates, license)
      file = "LICENSES/#{license}.txt"
      FileUtils.mkdir_p(File.join(unpacked, "LICENSES"))
      File.write(File.join(unpacked, file), text)
      @out.puts "Added #{file}, from #{crate['name']} #{crate['version']}"
      file
    end
    @out.puts "Added #{NOTICES}, for #{self.class.linked_packages(metadata, manifest).size} crates"
    [licenses, self.class.notices(metadata, manifest)]
  end

  # Where the gem carries Rust's standard library, copies Rust's notices for
  # it (RUST_NOTICES), and the texts of RUST_LICENSES that +shipped+ lacks,
  # from the toolchain's documentation folder into the gem, and returns the
  # files it wrote: Rust ships the notices with every toolchain, and they
  # list each crate the library is built from with its license and its
  # notices.
  private def add_rust_notices(unpacked, shipped)
    return [] unless @beside.values.flatten.any? { |name| name.match?(RUST_STD) }

    doc = @rust_doc || self.class.rust_doc
    FileUtils.cp(File.join(doc, "COPYRIGHT-library.html"), File.join(unpacked, RUST_NOTICES))
    texts = (RUST_LICENSES - shipped).map do |license|
      file = "LICENSES/#{license}.txt"
      FileUtils.mkdir_p(File.join(unpacked, "LICENSES"))
      FileUtils.cp(File.join(doc, "licenses", "#{license}.txt"), File.join(unpacked, file))
      file
    end
    @out.puts "Added #{RUST_NOTICES}, for Rust's standard library"
    [RUST_NOTICES, *texts]
  rescue SystemCallError => e
    raise Failure, "Rust's notices for its standard library could not be copied: #{e.message}"
  end

  # The section of NOTICES for Rust's standard library.
  private def rust_notices_section
    <<~MARKDOWN

      ## Rust's standard library

      License: Apache-2.0 OR MIT, with the exceptions #{RUST_NOTICES} lists

      The gem carries Rust's standard library beside each extension, as the
      Rust toolchain that compiled the extension holds it. #{RUST_NOTICES},
      beside this file, is that toolchain's own notices for the library:
      the license of each part of it, and each crate it is built from with
      its license, authors, and notices.
    MARKDOWN
  end

  # The documentation folder of the Rust toolchain rustc names, which holds
  # COPYRIGHT-library.html and the license texts.
  def self.rust_doc
    output, errors, status = Open3.capture3("rustc", "--print", "sysroot")
    raise Failure, "rustc --print sysroot failed:\n#{errors}" unless status.success?

    File.join(output.strip, "share", "doc", "rust")
  end

  # Fails the build when a file of the gem's own is available only under a
  # share-alike or copyleft license (PackageCheck.verify_own_licensing), as
  # delivering the gem fails it. A crate the extension links is not judged:
  # its notices and license text ship with its license.
  private def verify_licensing(built, work)
    return unless @reuse

    PackageCheck.verify_own_licensing(source_spec.name, built, extension_files, work)
    @out.puts "The gem's own files are REUSE-compliant, with no copyleft file"
  rescue PackageCheck::Failure => e
    raise Failure, e.message
  end

  private def package(unpacked, dir, notices = [])
    spec = self.spec(notices)
    FileUtils.mkdir_p(dir)
    output = File.join(File.expand_path(dir), spec.file_name)
    messages = StringIO.new
    Gem::DefaultUserInteraction.use_ui(Gem::StreamUI.new(StringIO.new, messages, messages, false)) do
      Dir.chdir(unpacked) { Gem::Package.build(spec, false, false, output) }
    end
    warnings = messages.string.lines.grep(/WARNING/)
    raise Failure, "#{spec.file_name} built with warnings:\n#{warnings.join}" if warnings.any?

    output
  rescue Gem::InvalidSpecificationException, Gem::Package::Error => e
    raise Failure, "#{spec&.file_name} did not build: #{e.message}\n#{messages&.string}"
  end

  # Runs +command+ as the gate runs its compile (CargoOutput): it fails on a
  # non-zero exit and on any rustc, Clippy, or Cargo warning in the output,
  # which make and rb_sys's Makefile let through. The environment is the
  # build's own less COMPILE_ENV, plus +env+, so a RUSTFLAGS the job sets
  # reaches Cargo.
  private def run!(*command, chdir:, env: {})
    CargoOutput.run!(*command, chdir:, out: @out, env: COMPILE_ENV.merge(UNBUNDLED, env))
  rescue CargoOutput::Failure => e
    raise Failure, e.message
  end

  private def source_spec
    Gem::Package.new(@source).spec
  end
end
