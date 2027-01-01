# frozen_string_literal: true

require "open3"
require "rbconfig"
require "yaml"
require_relative "../vendor/patched_crates"

# One gem under gems/, and what the root tasks need to know about it.
#
# Every gem is a plain folder with its own gemspec, Cargo workspace, and
# tests (docs/contributors/design/repository.md). The root Rakefile builds,
# tests, lints, and packages each one from this description, so adding a
# gem means adding an entry to FERRO_GEMS rather than another Rakefile.
#
# [short_name] The name in task names and commit scopes: +arboard+ for
#   <tt>rake test:arboard</tt> and <tt>feat(arboard): ...</tt>.
# [name] The gem's name, such as <tt>ferro-arboard</tt>.
# [record_number] The gem's bit in the name of a record of checked gems
#   (CheckedRuns): a number given once, when the gem is added to FERRO_GEMS,
#   never changed, and never given to another gem, even after this one is
#   removed, since a kept record would then read as checking that gem.
#   +nil+ for a gem outside FERRO_GEMS.
# [precompiled] The platforms CI builds the gem's precompiled gems for
#   (docs/contributors/design/repository.md, "Precompiled gems"), of
#   PRECOMPILED_PLATFORMS: an Array, empty for none, for every gem in
#   FERRO_GEMS, and +nil+ for a gem outside it. A gem that has one for a
#   platform needs only gems that have one for it too
#   (FerroGem.check_precompiled).
# [system_libraries] Whether the gem's precompiled gems for Linux list the
#   system's libraries that the files they carry link in
#   LICENSE-DEPENDENCIES.md, as ferro-tao's do, whose library of tao links
#   GTK 3 (SystemLibraries); false by default.
# [unlinted_sets] The option sets Clippy skips: those that compile no Rust
#   of the gem's that its default build doesn't, since the gem asks about
#   their features with <tt>cfg!(...)</tt>, whose two sides always compile,
#   or since they only turn defaults off. A run for one would read the same
#   lines again, and ferro-rfd's gtk4 took 19 s to compile GTK for it. Take
#   a set out of here when <tt>#[cfg(feature = "...")]</tt> comes to put
#   Rust of the gem's in that set alone, or Clippy never reads it.
# [crate] The native crate's directory, relative to the gem.
# [extension] The compiled extension's path inside the gem, without its
#   file extension.
# [packaged] The paths the gemspec ships, relative to the gem.
# [native_namespace] The module the native extension defines.
# [platform_sigs] Signature files that describe one platform's API, by the
#   platform name the extension reports: a path, or an Array of them, and a
#   file may serve several platforms; rbs:parity skips the others.
# [feature_sigs] Signature files that only a build with an option set has,
#   by the set's name: a Hash with +with+, the files only a build with the
#   set has, and +without+, the files only a build lacking it has, each a
#   path or an Array of them. RBS validation, Steep, and rbs:parity read a
#   build's files and leave the others out; none by default. The gem ships
#   every file, and a user's RBS reads them all, so no two declare one
#   method: a signature that differs between the builds, such as a return
#   type, is declared once, with a type that covers both.
# [platform_probe] Ruby source that prints the extension's platform name.
# [smoke] Ruby source the packaging check runs against the built gem.
# [rbs_libraries] The standard libraries whose types the gem's signatures
#   name, such as +ipaddr+ for ferro-url's IPAddr; by default those its
#   sig/manifest.yaml lists (FerroGem.manifest_libraries).
# [test_hooks] Whether the crate has the TEST_HOOKS feature, the hooks its
#   tests read inside the native layer; false by default.
# [option_sets] The Cargo features the gem offers at install
#   (docs/contributors/design/cargo-features.md): each option set's name,
#   and the arguments that choose it, which Cargo and the gem's extconf.rb
#   both take, as <tt>"gtk3" => %w[--no-default-features --features=gtk3]</tt>;
#   none by default.
# [needs] The short names of the gems this gem requires when it loads, as
#   ferro-urlpattern requires ferro-url, because the crate's own API names
#   url's types (docs/contributors/design/repository.md, "Which crates, in
#   which gem"). A change to a needed gem checks this gem too, the needed
#   gems compile before it, and its packaging check builds them with it;
#   none by default.
# [library_crates] The crates a gem that needs this one compiles against,
#   where this gem carries a shared library of its crate for other gems'
#   extensions to use: each folder of this gem, relative to it, by the
#   folder of the needing gem it is copied to, which is the same path, as
#   <tt>{ "ext/ferro_rb_sys_dylib" => "ext/ferro_rb_sys_dylib" }</tt>
#   (gems/rb_sys/docs/contributors/design.md, "A gem that uses
#   ferro-rb_sys"); none by default.
# [option_sig_platforms] The key of platform_sigs that a build with an option
#   set has, by the set's name, where it isn't the system's own name, as
#   platform_probe answers it: <tt>"d" => "linux-d"</tt>; none by default.
# [option_platforms] The platforms where a check of each option set can show
#   something that no other run does, by the set's name, as the extension
#   names them (+linux+, +macos+, +windows+): CI checks the set there, and the
#   pre-push hook when a push changes a file of the set's
#   (docs/contributors/design/gate.md, "The systems that check an option
#   set").
# [built_on] The platforms whose Ferro gems use the gem's crate, of
#   PLATFORMS. On any other, the gem's extconf.rb builds nothing and its Ruby
#   loads no extension, so the tasks compile, lint, and package none there
#   (docs/contributors/design/repository.md, "A crate that only some systems
#   use"); every platform by default.
# [display] Whether the gem's code or its tests can reach a display server,
#   so that CI's Wayland pass runs its tests again; true by default, so a
#   gem nobody has looked at takes the pass
#   (docs/contributors/design/gate.md, "The Wayland pass").
#
# A gem with test hooks builds them only here
# (.agents/skills/bind-crate/SKILL.md, Test hooks). Its crate declares the
# feature, empty, in its Cargo.toml; its extconf.rb adds it to rb_sys's
# features when given <tt>--enable-test-hooks</tt>, which the compile tasks pass and RubyGems
# does not unless the installer asks for it; Clippy and the Rust tests build it too, and Clippy also
# builds without it; and the packaging check compiles the gem again from
# its package, as an installed gem is, rather than load the repository's
# build with its hooks.
#
# A gem's option sets are built as an installer chooses them: Clippy lints
# each but +unlinted_sets+ on every system, CI tests each where that can show
# something (option_platforms), the pre-push gate tests a changed gem's sets
# there too (both through OptionSetCheck), and the full packaging check
# installs each from the built gem. FERRO_OPTIONS, as
# <tt>FERRO_OPTIONS=rfd:gtk3</tt>, chooses one set per gem for the compile
# task and the Rust tests, so the gem's tests run against that build.
class FerroGem < Data.define(:short_name, :name, :crate, :extension, :packaged, :native_namespace,
  :platform_sigs, :platform_probe, :smoke, :rbs_libraries, :test_hooks, :option_sets, :option_platforms, :option_sig_platforms, :feature_sigs,
  :needs, :library_crates, :record_number, :display, :built_on, :precompiled, :unlinted_sets,
  :system_libraries)
  # The Cargo feature that gates a gem's test hooks.
  TEST_HOOKS = "test-hooks"

  # The environment variable that chooses option sets: comma-separated
  # <tt>gem:set</tt> pairs, by each gem's short name and its set's name.
  OPTIONS = "FERRO_OPTIONS"

  # The platforms a gem builds for, as its extension names them.
  PLATFORMS = %w[linux macos windows].freeze

  # The platforms Ferro builds precompiled gems for, as RubyGems names them:
  # those the Rubies of tasks/precompiled_rubies.yml list.
  PRECOMPILED_PLATFORMS = YAML.safe_load_file(File.join(__dir__, "precompiled_rubies.yml")).fetch("rubies")
    .flat_map { |ruby| ruby.fetch("platforms") }.uniq.freeze

  # Creates the description, with the standard libraries of the gem's
  # manifest, a display it can reach, and no test hooks, no option sets, no
  # feature signatures, and no library crates unless given, built on every
  # platform.
  def initialize(short_name:, rbs_libraries: FerroGem.manifest_libraries(short_name), test_hooks: false,
    option_sets: {}, option_platforms: {}, option_sig_platforms: {}, feature_sigs: {}, needs: [], library_crates: {}, record_number: nil,
    display: true, built_on: PLATFORMS, precompiled: nil, unlinted_sets: [], system_libraries: false, **fields
  )
    super
  end

  # The standard libraries that the sig/manifest.yaml of the gem in
  # <tt>gems/short_name</tt> lists, or none for a gem with no manifest. A
  # manifest also lists each Ferro gem that <tt>rbs -r</tt> has to load,
  # which is no standard library.
  def self.manifest_libraries(short_name)
    manifest = File.expand_path("../gems/#{short_name}/sig/manifest.yaml", __dir__)
    return [] unless File.file?(manifest)

    YAML.safe_load_file(manifest).fetch("dependencies").map { |dependency| dependency.fetch("name") }.grep_v(/\Aferro-/)
  end

  # The platform of PLATFORMS that Ruby's +host_os+ names, or +nil+ for
  # another.
  def self.host_platform(host_os = RbConfig::CONFIG["host_os"])
    case host_os
    when /linux/ then "linux"
    when /darwin/ then "macos"
    when /mingw|mswin/ then "windows"
    end
  end

  # Raises ArgumentError unless each of +gems+ states its precompiled
  # platforms, names only PRECOMPILED_PLATFORMS, and needs only gems that
  # have a precompiled gem for each platform it has one for: its precompiled
  # gem requires theirs, so without them it would not install with no Rust.
  def self.check_precompiled(gems)
    by_name = gems.to_h { |gem| [gem.short_name, gem] }
    gems.each do |gem|
      unless gem.precompiled
        raise ArgumentError, "#{gem.name} states no precompiled:; give the platforms it has precompiled gems " \
          "for, or [] for none"
      end

      unknown = gem.precompiled - PRECOMPILED_PLATFORMS
      unless unknown.empty?
        raise ArgumentError, "#{gem.name} names #{unknown.join(', ')} in precompiled:, and Ferro builds for " \
          "#{PRECOMPILED_PLATFORMS.join(', ')}"
      end
    end
    gems.each do |gem|
      gem.needs.map { |short| by_name.fetch(short) }.each do |needed|
        missing = gem.precompiled - needed.precompiled
        next if missing.empty?

        raise ArgumentError, "#{gem.name} has precompiled gems for #{missing.join(', ')}, and needs #{needed.name}, " \
          "which has none there"
      end
    end
  end

  # For each of PRECOMPILED_PLATFORMS, the short names among +names+ of the
  # gems of +gems+ that have a precompiled gem for it, in +gems+' order,
  # which puts each after the gems it needs, separated by spaces: what
  # CI's job of each platform builds.
  def self.precompiled_builds(names, gems = FERRO_GEMS)
    PRECOMPILED_PLATFORMS.to_h do |platform|
      built = gems.select { |gem| gem.precompiled.include?(platform) && names.include?(gem.short_name) }
      [platform, built.map(&:short_name).join(" ")]
    end
  end

  # Whether the gem has an extension to compile on +platform+ (built_on).
  def built_on?(platform = FerroGem.host_platform)
    built_on.include?(platform)
  end

  # The names of the option sets that are checked on +platform+
  # (option_platforms).
  def option_sets_on(platform = FerroGem.host_platform)
    option_sets.keys.select { |set| option_platforms.fetch(set, []).include?(platform) }
  end

  # The option set +env+ chooses for each of +gems+ that it names, by short
  # name. Raises ArgumentError for a gem or a set that does not exist, or
  # for two sets of one gem, so a mistyped choice never builds the default
  # in its place.
  def self.chosen_sets(gems, env = ENV)
    env.fetch(OPTIONS, "").split(",").map(&:strip).reject(&:empty?).each_with_object({}) do |choice, chosen|
      short, set = choice.split(":", 2)
      gem = gems.find { |each| each.short_name == short }
      raise ArgumentError, "#{OPTIONS}: no gem is named #{short.inspect} (in #{choice.inspect})" unless gem
      unless gem.option_sets.key?(set)
        raise ArgumentError, "#{OPTIONS}: #{gem.name} offers no option set #{set.inspect}; " \
          "it offers #{gem.option_sets.keys.inspect}"
      end
      raise ArgumentError, "#{OPTIONS}: #{gem.name} builds one option set, not #{chosen[short]} and #{set}" if chosen[short]

      chosen[short] = set
    end
  end

  # The name of the option set +env+ chooses for this gem, or +nil+ for
  # its default build.
  def chosen_set(env = ENV, gems = FERRO_GEMS)
    FerroGem.chosen_sets(gems, env)[short_name]
  end

  # The arguments of the option set +env+ chooses for this gem, for its
  # extconf.rb and for Cargo; none for its default build.
  def chosen_options(env = ENV, gems = FERRO_GEMS)
    set = chosen_set(env, gems)
    set ? option_sets.fetch(set) : []
  end

  # Where rake-compiler configures and compiles the extension: +tmp+ for
  # the default build, and a folder of each option set's own, so a
  # Makefile written with one set's options never serves another build.
  def build_tmp_dir(env = ENV, gems = FERRO_GEMS)
    set = chosen_set(env, gems)
    set ? File.join("tmp", "options", short_name, set) : "tmp"
  end

  # Each set of Cargo arguments Clippy lints the gem with: the default
  # build, the test hooks, and each option set but #unlinted_sets, with the
  # test hooks where the gem has them, as the repository compiles it.
  def clippy_feature_sets
    [[], test_hooks_features, *option_sets.except(*unlinted_sets).values.map { |options| options + test_hooks_features }].uniq
  end

  # The cargo arguments that build the test hooks, if the gem has them.
  def test_hooks_features
    test_hooks ? ["--features", TEST_HOOKS] : []
  end

  # The extconf.rb arguments that build the test hooks, if the gem has
  # them.
  def test_hooks_config
    test_hooks ? ["--enable-#{TEST_HOOKS}"] : []
  end

  # The arguments of <tt>rbs validate</tt> for +gems+ as +env+ builds them
  # (+all+ is every gem, which +env+'s choices name): every standard
  # library their signatures name, then each gem's signature directory, or
  # the files of it that remain when its build lacks some.
  def self.rbs_validate_arguments(gems, env = ENV, all = FERRO_GEMS)
    read = gems.flat_map { |gem| gem.with_needed(all) }.uniq
    libraries = read.flat_map(&:rbs_libraries).uniq.flat_map { |library| ["-r", library] }
    [*libraries, *read.flat_map { |gem| gem.sig_inputs(env, all) }.flat_map { |path| ["-I", path] }, "validate"]
  end

  # This gem and the gems it needs, of +all+, each needed gem before the
  # gems that need it: the gems whose signatures RBS and Steep read to
  # check this gem's, since its signatures name their types, as
  # ferro-urlpattern's name Ferro::Url::Url.
  def with_needed(all = FERRO_GEMS)
    gems = all.to_h { |gem| [gem.short_name, gem] }.merge(short_name => self)
    FerroGem.needed_first(short_name) { |short| gems.fetch(short).needs }.map { |short| gems.fetch(short) }
  end

  # +last+ and everything it needs, each after what it needs itself. The
  # block answers what one needs, and is asked once for each: a gem lists
  # every gem below it in its needs, so following every path to a gem would
  # double the work with each gem added below another.
  def self.needed_first(last, &needs)
    seen = Set.new
    ordered = []
    visit = lambda do |each|
      next unless seen.add?(each)

      needs.call(each).each(&visit)
      ordered << each
    end
    visit.call(last)
    ordered
  end

  # The library crates of the gems this gem needs, of +all+, which it
  # compiles against: each needed gem's name, the crate's folder in that
  # gem, and the folder of this gem it is copied to (library_crates).
  def needed_library_crates(all = FERRO_GEMS)
    needs.flat_map do |short|
      needed = all.find { |gem| gem.short_name == short }
      needed.library_crates.map { |source, folder| [needed, source, folder] }
    end
  end

  # The standard libraries RBS loads to read this gem's signatures and
  # those of the gems it needs (with_needed).
  def sig_libraries(all = FERRO_GEMS)
    with_needed(all).flat_map(&:rbs_libraries).uniq
  end

  # What RBS reads for this gem's signatures in the build +env+ chooses:
  # the directory, or each file in it but those the build lacks (RBS has no
  # way to leave one file out of a directory).
  def sig_inputs(env = ENV, gems = FERRO_GEMS)
    absent = absent_sigs(env, gems)
    sig_dir = File.join(dir, "sig")
    return [sig_dir] if absent.empty?

    Dir.glob("**/*.rbs", base: sig_dir).sort.map { |file| File.join(sig_dir, file) } - absent
  end

  # The signature files that describe what the build +env+ chooses lacks,
  # relative to the repository: a feature's +with+ files unless the build
  # chose its set, and its +without+ files if it did. A +with+ file of the
  # chosen set is not left out, so two sets may share one, and a +without+
  # file of the chosen set is left out though another set's +without+
  # lists it too, as for two sets that each leave a renderer out.
  def absent_sigs(env = ENV, gems = FERRO_GEMS)
    chosen = chosen_set(env, gems)
    kept = []
    left = []
    feature_sigs.each do |set, sides|
      with, without = sides.values_at(:with, :without).map { |paths| Array(paths) }
      if set == chosen
        kept.concat(with)
        left.concat(without)
      else
        left.concat(with)
      end
    end
    (left - kept).uniq.map { |path| File.join(dir, path) }
  end

  # The Ruby files that define what the build +env+ chooses lacks,
  # relative to the repository: each absent signature file's counterpart
  # under +lib/+, where one exists, as <tt>lib/ferro/usage_lib/docs.rb</tt>
  # stands beside <tt>sig/ferro/usage_lib/docs.rbs</tt>. A gem loads such a
  # file only in a build that has its feature, and Steep leaves it
  # unchecked in the others, whose signatures leave it out.
  def absent_code(env = ENV, gems = FERRO_GEMS)
    absent_sigs(env, gems).map { |path| path.sub(%r{/sig/(.*)\.rbs\z}, '/lib/\\1.rb') }
      .select { |path| File.file?(File.expand_path("../#{path}", __dir__)) }
  end

  # Whether the gem only holds its crate for other gems' extensions, and
  # binds none of its items to Ruby yet (FerroGem.ruby_api?). Its version is
  # then about those extensions, and each gem that needs it accepts a range of
  # its releases (docs/contributors/design/repository.md, "The version of a
  # gem that only holds a library").
  def library_only?
    !FerroGem.ruby_api?(File.expand_path("../#{dir}", __dir__))
  end

  # Whether the gem in the folder +dir+, of the repository or of a package,
  # has a Ruby API: whether a signature it publishes declares a method, as
  # .config/rdoculous/gem-index.html.erb tells the gems apart too.
  def self.ruby_api?(dir)
    Dir.glob("sig/**/*.rbs", base: dir).reject { |path| hidden_sig?(path) }
      .any? { |path| File.read(File.join(dir, path), encoding: "UTF-8").match?(/^\s*(?:def|attr_\w+) /) }
  end

  # What the gem requires of each Ferro gem that it needs, by that gem's
  # name, as its needs.yml lists it: empty for ferro-std, which has none.
  def requirements
    file = File.expand_path(File.join("..", dir, crate, "needs.yml"), __dir__)
    File.file?(file) ? YAML.safe_load_file(file) : {}
  end

  # The gem's directory, relative to the repository.
  def dir
    File.join("gems", short_name)
  end

  # The gemspec's path, relative to the repository.
  def gemspec_path
    File.join(dir, "#{name}.gemspec")
  end

  # The loaded gemspec.
  def spec
    Gem::Specification.load(gemspec_path)
  end

  # The native extension's name, as rake-compiler and rb_sys know it.
  def extension_name
    File.basename(crate)
  end

  # The directory the compiled extension lands in, relative to the
  # repository.
  def extension_dir
    File.join(dir, File.dirname(extension))
  end

  # The compiled extension's path, relative to the repository.
  def extension_file
    File.join(dir, "#{extension}.#{RbConfig::CONFIG['DLEXT']}")
  end

  # The folders the gem takes its patched crates from, relative to the gem
  # (PatchedCrates#folders).
  def patched_crates
    PatchedCrates.new(root: File.expand_path("..", __dir__)).folders(dir)
  end

  # The platform the compiled extension was built for, read from the
  # extension itself so it always agrees with the crate's cfg.
  def platform
    output, status = Open3.capture2(RbConfig.ruby, "-I", File.join(dir, "lib"), "-e", platform_probe)
    raise "#{name}: could not read the extension's platform (compile first)" unless status.success?

    output.strip
  end

  # The signature files that belong to other platforms than +platform+,
  # and not to +platform+ itself.
  def foreign_sigs(platform)
    own = Array(platform_sigs[platform])
    (platform_sigs.reject { |name, _| name == platform }.values.flat_map { |paths| Array(paths) } - own).uniq
      .map { |path| File.join(dir, path) }
  end

  # Whether +platform+ alone has something that the gem's documentation
  # describes: a signature file RDoc reads (HIDDEN_SIG) that describes the
  # API there, in some build, and on no other platform, or anything a gem
  # binds that only +platform+ builds.
  def documented_alone_on?(platform)
    return true if built_on == [platform] && !library_only?

    own, others = platform_sigs.partition { |name, _| name.split("-").first == platform }
      .map { |sides| sides.flat_map { |_, paths| Array(paths) } }
    (own - others).any? { |path| !FerroGem.hidden_sig?(path) }
  end

  # The option sets whose checks on +platform+ have the documentation checks
  # read a signature file that no earlier run of them reads: not the default
  # build on any system, nor a set before them, in PLATFORMS' order and then
  # option_sets' (docs/contributors/design/gate.md, "The documentation checks
  # of an option set").
  def documenting_sets_on(platform = FerroGem.host_platform)
    read = PLATFORMS.flat_map { |system| documented_in(platform_sigs[system]) }
    found = PLATFORMS.to_h do |system|
      sets = option_sets_on(system).select do |set|
        added = documented_in(platform_sigs[option_sig_platforms.fetch(set, system)], feature_sigs.dig(set, :with)) - read
        read.concat(added)
        !added.empty?
      end
      [system, sets]
    end
    found.fetch(platform, [])
  end

  # The files among +sigs+, each a path, an Array of them, or +nil+, that
  # RDoc reads (HIDDEN_SIG).
  private def documented_in(*sigs)
    sigs.flat_map { |paths| Array(paths) }.reject { |path| FerroGem.hidden_sig?(path) }
  end

  # A signature file RDoc does not read: <tt>native.rbs</tt> holds the
  # extension's +Native+ module, and <tt>internal.rbs</tt> what Ruby keeps
  # from its users (a class or module marked <tt>:nodoc:</tt>, a private
  # constant, an interface); <tt>native_linux.rbs</tt> and
  # <tt>internal_linux.rbs</tt> hold one platform's part
  # (docs/contributors/design/gate.md, "Doc comments in sig/").
  HIDDEN_SIG = %r{(?:\A|/)(?:native|internal)(?:_[a-z0-9_]+)?\.rbs\z}

  # Whether RDoc leaves the signature file +path+ unread (HIDDEN_SIG).
  def self.hidden_sig?(path)
    HIDDEN_SIG.match?(path)
  end

  # The signature files RDoc reads for the gem, relative to the
  # repository: each but the hidden ones.
  def documented_sigs
    Dir.glob("**/*.rbs", base: File.join(dir, "sig")).sort.map { |file| File.join(dir, "sig", file) }
      .reject { |path| FerroGem.hidden_sig?(path) }
  end

  # The files the repository's RDoc reads for the gem, as patterns
  # relative to the repository.
  def rdoc_files
    ["#{dir}/README.rdoc", "#{dir}/lib/**/*.rb", *documented_sigs]
  end
end

# The gems this repository publishes, in dependency order.
FERRO_GEMS = [
  FerroGem.new(
    short_name: "std",
    name: "ferro-std",
    record_number: 0,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_std",
    extension: "lib/ferro/std/ferro_std",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Std",
    platform_sigs: { "windows" => "sig/ferro/std/native_windows.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].match?(/mingw|mswin/) ? "windows" : "any"),
    smoke: <<~RUBY),
      require "ferro/std"
      # The extension loads only with std's shared library beside it
      # (gems/std/test/test_linking.rb), so the package carries the library
      # there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_std.") }
      abort "the extension did not load" unless extension
      std = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?std-\\h+\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of std beside \#{extension}" unless std
      puts "ferro-std \#{Ferro::Std::VERSION} loads Rust's standard library, \#{std}"
    RUBY
  FerroGem.new(
    short_name: "rb_sys",
    name: "ferro-rb_sys",
    record_number: 1,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_rb_sys",
    extension: "lib/ferro/rb_sys/ferro_rb_sys",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::RbSys",
    platform_sigs: {},
    platform_probe: %(require "ferro/rb_sys"; print "any"),
    needs: %w[std],
    library_crates: { "ext/ferro_rb_sys_dylib" => "ext/ferro_rb_sys_dylib" },
    smoke: <<~RUBY),
      require "ferro/rb_sys"
      # The extension loads only with rb-sys's shared library beside it
      # (gems/rb_sys/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_rb_sys.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_rb_sys_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of rb-sys beside \#{extension}" unless dylib
      # The extension runs on ferro-std's copy of std, which a copy beside
      # it would duplicate (docs/contributors/adr/008.md).
      std = Dir.children(File.dirname(extension)).grep(/\\A(?:lib)?std-\\h+\\.(?:so|dylib|dll)\\z/)
      abort "a copy of std beside \#{extension}: \#{std.join(", ")}" unless std.empty?
      puts "ferro-rb_sys \#{Ferro::RbSys::VERSION} loads rb-sys, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "bytes",
    name: "ferro-bytes",
    record_number: 2,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_bytes",
    extension: "lib/ferro/bytes/ferro_bytes",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Bytes",
    platform_sigs: {},
    platform_probe: %(require "ferro/bytes"; print "any"),
    needs: %w[std rb_sys],
    library_crates: { "ext/ferro_bytes_dylib" => "ext/ferro_bytes_dylib" },
    smoke: <<~RUBY),
      require "ferro/bytes"
      # The extension loads only with the shared library of bytes beside it
      # (gems/bytes/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_bytes.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_bytes_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of bytes beside \#{extension}" unless dylib
      puts "ferro-bytes \#{Ferro::Bytes::VERSION} loads bytes, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "magnus",
    name: "ferro-magnus",
    record_number: 3,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_magnus",
    extension: "lib/ferro/magnus/ferro_magnus",
    packaged: %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Magnus",
    platform_sigs: {},
    platform_probe: %(require "ferro/magnus"; print "any"),
    needs: %w[std rb_sys bytes],
    # magnus's path in a workspace is hashed into its symbols' names, so a
    # gem that uses the library holds the patched magnus at the path it has
    # here (gems/magnus/docs/contributors/design.md, "magnus's path").
    library_crates: {
      "ext/ferro_magnus_dylib" => "ext/ferro_magnus_dylib",
      "vendor/magnus_magnus" => "vendor/magnus_magnus",
    },
    smoke: <<~RUBY),
      require "ferro/magnus"
      # The extension loads only with the shared library of magnus beside it
      # (gems/magnus/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_magnus.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_magnus_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of magnus beside \#{extension}" unless dylib
      puts "ferro-magnus \#{Ferro::Magnus::VERSION} loads magnus, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "percent_encoding",
    name: "ferro-percent_encoding",
    record_number: 4,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_percent_encoding",
    extension: "lib/ferro/percent_encoding/ferro_percent_encoding",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::PercentEncoding",
    platform_sigs: {},
    platform_probe: %(require "ferro/percent_encoding"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # The library crate defines the wrapped AsciiSet, whose symbols' names
    # Cargo hashes with the crate's path in a workspace, so a gem that uses
    # the library holds the crate at the path it has here
    # (gems/percent_encoding/docs/contributors/design.md, "Wrapped types").
    library_crates: { "ext/ferro_percent_encoding_dylib" => "ext/ferro_percent_encoding_dylib" },
    test_hooks: true,
    smoke: <<~RUBY),
      require "ferro/percent_encoding"
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::PercentEncoding.const_get(:Native).const_defined?(:TEST_HOOKS)
      # The extension loads only with the shared library of percent-encoding
      # beside it (gems/percent_encoding/test/test_linking.rb), so the
      # package carries the library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_percent_encoding.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_percent_encoding_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of percent-encoding beside \#{extension}" unless dylib
      encoded = Ferro::PercentEncoding.utf8_percent_encode("a b", Ferro::PercentEncoding::NON_ALPHANUMERIC).to_s
      abort "a b encodes as \#{encoded.inspect}" unless encoded == "a%20b"
      puts "ferro-percent_encoding \#{Ferro::PercentEncoding::VERSION} loads percent-encoding, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "form_urlencoded",
    name: "ferro-form_urlencoded",
    record_number: 5,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_form_urlencoded",
    extension: "lib/ferro/form_urlencoded/ferro_form_urlencoded",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::FormUrlencoded",
    platform_sigs: {},
    platform_probe: %(require "ferro/form_urlencoded"; print "any"),
    needs: %w[std rb_sys bytes magnus percent_encoding],
    # The library holds the crate's wrapped types, whose symbols' names Cargo
    # hashes with the crate's path in a workspace, so a gem that uses the
    # library holds it, and ferro_form_urlencoded_core, which it links, at the
    # paths they have here
    # (gems/form_urlencoded/docs/contributors/design.md, "A gem that uses
    # ferro-form_urlencoded").
    library_crates: {
      "ext/ferro_form_urlencoded_dylib" => "ext/ferro_form_urlencoded_dylib",
      "ext/ferro_form_urlencoded_core" => "ext/ferro_form_urlencoded_core",
    },
    smoke: <<~RUBY),
      require "ferro/form_urlencoded"
      # The extension loads only with the shared library of form_urlencoded
      # beside it (gems/form_urlencoded/test/test_linking.rb), so the package
      # carries the library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_form_urlencoded.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_form_urlencoded_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of form_urlencoded beside \#{extension}" unless dylib
      # form_urlencoded is pure computation, so the smoke test runs it.
      pairs = Ferro::FormUrlencoded.parse("a=1&b=two+words").to_a
      abort "form_urlencoded did not parse: \#{pairs}" unless pairs == [["a", "1"], ["b", "two words"]]
      encoded = Ferro::FormUrlencoded::Serializer.new(+"").append_pair("q", "a b&c").finish
      abort "form_urlencoded did not serialize: \#{encoded}" unless encoded == "q=a+b%26c"
      puts "ferro-form_urlencoded \#{Ferro::FormUrlencoded::VERSION} loads form_urlencoded, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "stable_deref_trait",
    name: "ferro-stable_deref_trait",
    record_number: 6,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_stable_deref_trait",
    extension: "lib/ferro/stable_deref_trait/ferro_stable_deref_trait",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::StableDerefTrait",
    platform_sigs: {},
    platform_probe: %(require "ferro/stable_deref_trait"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_stable_deref_trait_dylib" => "ext/ferro_stable_deref_trait_dylib" },
    smoke: <<~RUBY),
      require "ferro/stable_deref_trait"
      # The package carries the shared library of stable_deref_trait beside
      # the extension, which names it on macOS
      # (gems/stable_deref_trait/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_stable_deref_trait.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_stable_deref_trait_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of stable_deref_trait beside \#{extension}" unless dylib
      puts "ferro-stable_deref_trait \#{Ferro::StableDerefTrait::VERSION} carries stable_deref_trait, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "writeable",
    name: "ferro-writeable",
    record_number: 7,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_writeable",
    extension: "lib/ferro/writeable/ferro_writeable",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Writeable",
    platform_sigs: {},
    platform_probe: %(require "ferro/writeable"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/writeable/docs/contributors/design.md, "A gem that uses
    # ferro-writeable").
    library_crates: { "ext/ferro_writeable_dylib" => "ext/ferro_writeable_dylib" },
    smoke: <<~RUBY),
      require "ferro/writeable"
      # The extension loads only with the shared library of writeable beside
      # it (gems/writeable/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_writeable.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_writeable_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of writeable beside \#{extension}" unless dylib
      puts "ferro-writeable \#{Ferro::Writeable::VERSION} loads writeable, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "zerofrom",
    name: "ferro-zerofrom",
    record_number: 8,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_zerofrom",
    extension: "lib/ferro/zerofrom/ferro_zerofrom",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Zerofrom",
    platform_sigs: {},
    platform_probe: %(require "ferro/zerofrom"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_zerofrom_dylib" => "ext/ferro_zerofrom_dylib" },
    smoke: <<~RUBY),
      require "ferro/zerofrom"
      # A gem that uses zerofrom's shared library records it on macOS
      # (gems/zerofrom/docs/contributors/design.md, "Where the library is
      # found"), so the package carries it beside the extension.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_zerofrom.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_zerofrom_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of zerofrom beside \#{extension}" unless dylib
      puts "ferro-zerofrom \#{Ferro::Zerofrom::VERSION} loads, with zerofrom's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "libc",
    name: "ferro-libc",
    record_number: 36,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_libc",
    extension: "lib/ferro/libc/ferro_libc",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Libc",
    platform_sigs: {},
    platform_probe: %(require "ferro/libc"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_libc_dylib" => "ext/ferro_libc_dylib" },
    smoke: <<~RUBY),
      require "ferro/libc"
      # A gem that uses libc's shared library records it on macOS
      # (gems/libc/docs/contributors/design.md, "Where the library is
      # found"), so the package carries it beside the extension.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_libc.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_libc_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of libc beside \#{extension}" unless dylib
      puts "ferro-libc \#{Ferro::Libc::VERSION} loads, with libc's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "smallvec",
    name: "ferro-smallvec",
    record_number: 37,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_smallvec",
    extension: "lib/ferro/smallvec/ferro_smallvec",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Smallvec",
    platform_sigs: {},
    platform_probe: %(require "ferro/smallvec"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_smallvec_dylib" => "ext/ferro_smallvec_dylib" },
    smoke: <<~RUBY),
      require "ferro/smallvec"
      # The extension loads only with the shared library of smallvec beside
      # it (gems/smallvec/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_smallvec.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_smallvec_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of smallvec beside \#{extension}" unless dylib
      puts "ferro-smallvec \#{Ferro::Smallvec::VERSION} loads smallvec, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "bitflags",
    name: "ferro-bitflags",
    record_number: 40,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_bitflags",
    extension: "lib/ferro/bitflags/ferro_bitflags",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Bitflags",
    platform_sigs: {},
    platform_probe: %(require "ferro/bitflags"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_bitflags_dylib" => "ext/ferro_bitflags_dylib" },
    smoke: <<~RUBY),
      require "ferro/bitflags"
      # The extension loads only with the shared library of bitflags beside
      # it (gems/bitflags/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_bitflags.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_bitflags_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of bitflags beside \#{extension}" unless dylib
      puts "ferro-bitflags \#{Ferro::Bitflags::VERSION} loads, with bitflags's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "cfg_if",
    name: "ferro-cfg_if",
    record_number: 41,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_cfg_if",
    extension: "lib/ferro/cfg_if/ferro_cfg_if",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::CfgIf",
    platform_sigs: {},
    platform_probe: %(require "ferro/cfg_if"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_cfg_if_dylib" => "ext/ferro_cfg_if_dylib" },
    smoke: <<~RUBY),
      require "ferro/cfg_if"
      # A gem that uses cfg-if's shared library records it on macOS
      # (gems/cfg_if/docs/contributors/design.md, "Where the library is
      # found"), so the package carries it beside the extension.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_cfg_if.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_cfg_if_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of cfg-if beside \#{extension}" unless dylib
      puts "ferro-cfg_if \#{Ferro::CfgIf::VERSION} loads, with cfg-if's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "log",
    name: "ferro-log",
    record_number: 51,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_log",
    extension: "lib/ferro/log/ferro_log",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Log",
    platform_sigs: {},
    platform_probe: %(require "ferro/log"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_log_dylib" => "ext/ferro_log_dylib" },
    smoke: <<~RUBY),
      require "ferro/log"
      # The extension loads only with the shared library of log beside it
      # (gems/log/test/test_linking.rb), so the package carries the library
      # there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_log.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_log_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of log beside \#{extension}" unless dylib
      puts "ferro-log \#{Ferro::Log::VERSION} loads, with log's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "once_cell",
    name: "ferro-once_cell",
    record_number: 52,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_once_cell",
    extension: "lib/ferro/once_cell/ferro_once_cell",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::OnceCell",
    platform_sigs: {},
    platform_probe: %(require "ferro/once_cell"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_once_cell_dylib" => "ext/ferro_once_cell_dylib" },
    smoke: <<~RUBY),
      require "ferro/once_cell"
      # The extension loads only with the shared library of once_cell beside it
      # (gems/once_cell/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_once_cell.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_once_cell_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of once_cell beside \#{extension}" unless dylib
      puts "ferro-once_cell \#{Ferro::OnceCell::VERSION} loads, with once_cell's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "crossbeam_utils",
    name: "ferro-crossbeam_utils",
    record_number: 60,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_crossbeam_utils",
    extension: "lib/ferro/crossbeam_utils/ferro_crossbeam_utils",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::CrossbeamUtils",
    platform_sigs: {},
    platform_probe: %(require "ferro/crossbeam_utils"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_crossbeam_utils_dylib" => "ext/ferro_crossbeam_utils_dylib" },
    smoke: <<~RUBY),
      require "ferro/crossbeam_utils"
      # The extension loads only with the shared library of crossbeam-utils
      # beside it (gems/crossbeam_utils/test/test_linking.rb), so the package
      # carries the library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_crossbeam_utils.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_crossbeam_utils_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of crossbeam-utils beside \#{extension}" unless dylib
      puts "ferro-crossbeam_utils \#{Ferro::CrossbeamUtils::VERSION} loads, with crossbeam-utils's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "crossbeam_channel",
    name: "ferro-crossbeam_channel",
    record_number: 70,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_crossbeam_channel",
    extension: "lib/ferro/crossbeam_channel/ferro_crossbeam_channel",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::CrossbeamChannel",
    platform_sigs: {},
    platform_probe: %(require "ferro/crossbeam_channel"; print "any"),
    needs: %w[std rb_sys bytes magnus crossbeam_utils],
    library_crates: { "ext/ferro_crossbeam_channel_dylib" => "ext/ferro_crossbeam_channel_dylib" },
    smoke: <<~RUBY),
      require "ferro/crossbeam_channel"
      # The extension loads only with the shared library of crossbeam-channel
      # beside it (gems/crossbeam_channel/test/test_linking.rb), so the package
      # carries the library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_crossbeam_channel.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_crossbeam_channel_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of crossbeam-channel beside \#{extension}" unless dylib
      puts "ferro-crossbeam_channel \#{Ferro::CrossbeamChannel::VERSION} loads, with crossbeam-channel's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "thiserror",
    name: "ferro-thiserror",
    record_number: 90,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_thiserror",
    extension: "lib/ferro/thiserror/ferro_thiserror",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Thiserror",
    platform_sigs: {},
    platform_probe: %(require "ferro/thiserror"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_thiserror_dylib" => "ext/ferro_thiserror_dylib" },
    smoke: <<~RUBY),
      require "ferro/thiserror"
      # A gem that uses thiserror's shared library records it on macOS
      # (gems/thiserror/docs/contributors/design.md, "Where the library is
      # found"), so the package carries it beside the extension.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_thiserror.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_thiserror_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of thiserror beside \#{extension}" unless dylib
      puts "ferro-thiserror \#{Ferro::Thiserror::VERSION} loads, with thiserror's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "rustix",
    name: "ferro-rustix",
    record_number: 96,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[linux],
    crate: "ext/ferro_rustix",
    extension: "lib/ferro/rustix/ferro_rustix",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Rustix",
    platform_sigs: { "linux" => "sig/ferro/rustix/native_linux.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("linux") ? "linux" : "any"),
    needs: %w[std rb_sys bytes magnus bitflags],
    library_crates: { "ext/ferro_rustix_dylib" => "ext/ferro_rustix_dylib" },
    smoke: <<~RUBY),
      require "ferro/rustix"
      # The gem has an extension on Linux alone, which carries
      # rustix's shared library beside it
      # (gems/rustix/test/test_linux_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_rustix.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\Alibferro_rustix_dylib\\.(?:so|dylib)\\z/) }
        abort "no shared library of rustix beside \#{extension}" unless dylib
        puts "ferro-rustix \#{Ferro::Rustix::VERSION} loads, with rustix's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses rustix: \#{native.join(", ")}" unless native.empty?
        puts "ferro-rustix \#{Ferro::Rustix::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "x11rb",
    name: "ferro-x11rb",
    record_number: 107,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    built_on: %w[linux],
    crate: "ext/ferro_x11rb",
    extension: "lib/ferro/x11rb/ferro_x11rb",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::X11rb",
    platform_sigs: { "linux" => "sig/ferro/x11rb/native_linux.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("linux") ? "linux" : "any"),
    needs: %w[std rb_sys bytes magnus bitflags rustix],
    library_crates: { "ext/ferro_x11rb_dylib" => "ext/ferro_x11rb_dylib" },
    smoke: <<~RUBY),
      require "ferro/x11rb"
      # The gem has an extension on Linux alone, which carries
      # x11rb's shared library beside it
      # (gems/x11rb/test/test_linux_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_x11rb.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\Alibferro_x11rb_dylib\\.(?:so|dylib)\\z/) }
        abort "no shared library of x11rb beside \#{extension}" unless dylib
        puts "ferro-x11rb \#{Ferro::X11rb::VERSION} loads, with x11rb's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses x11rb: \#{native.join(", ")}" unless native.empty?
        puts "ferro-x11rb \#{Ferro::X11rb::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "pin_project_lite",
    name: "ferro-pin_project_lite",
    record_number: 98,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[linux macos],
    crate: "ext/ferro_pin_project_lite",
    extension: "lib/ferro/pin_project_lite/ferro_pin_project_lite",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::PinProjectLite",
    platform_sigs: { "linux" => "sig/ferro/pin_project_lite/native_unix.rbs", "macos" => "sig/ferro/pin_project_lite/native_unix.rbs" },
    platform_probe: %(print case RbConfig::CONFIG["host_os"] when /linux/ then "linux" when /darwin/ then "macos" else "any" end),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_pin_project_lite_dylib" => "ext/ferro_pin_project_lite_dylib" },
    smoke: <<~RUBY),
      require "ferro/pin_project_lite"
      # The gem has an extension on Linux and macOS alone, which carries
      # pin-project-lite's shared library beside it
      # (gems/pin_project_lite/test/test_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux|darwin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_pin_project_lite.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\Alibferro_pin_project_lite_dylib\\.(?:so|dylib)\\z/) }
        abort "no shared library of pin-project-lite beside \#{extension}" unless dylib
        puts "ferro-pin_project_lite \#{Ferro::PinProjectLite::VERSION} loads, with pin-project-lite's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses pin-project-lite: \#{native.join(", ")}" unless native.empty?
        puts "ferro-pin_project_lite \#{Ferro::PinProjectLite::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "futures_core",
    name: "ferro-futures_core",
    record_number: 99,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[linux macos],
    crate: "ext/ferro_futures_core",
    extension: "lib/ferro/futures_core/ferro_futures_core",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::FuturesCore",
    platform_sigs: { "linux" => "sig/ferro/futures_core/native_unix.rbs", "macos" => "sig/ferro/futures_core/native_unix.rbs" },
    platform_probe: %(print case RbConfig::CONFIG["host_os"] when /linux/ then "linux" when /darwin/ then "macos" else "any" end),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_futures_core_dylib" => "ext/ferro_futures_core_dylib" },
    smoke: <<~RUBY),
      require "ferro/futures_core"
      # The gem has an extension on Linux and macOS alone, which carries
      # futures-core's shared library beside it
      # (gems/futures_core/test/test_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux|darwin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_futures_core.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\Alibferro_futures_core_dylib\\.(?:so|dylib)\\z/) }
        abort "no shared library of futures-core beside \#{extension}" unless dylib
        puts "ferro-futures_core \#{Ferro::FuturesCore::VERSION} loads, with futures-core's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses futures-core: \#{native.join(", ")}" unless native.empty?
        puts "ferro-futures_core \#{Ferro::FuturesCore::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "windows_link",
    name: "ferro-windows_link",
    record_number: 100,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[windows],
    crate: "ext/ferro_windows_link",
    extension: "lib/ferro/windows_link/ferro_windows_link",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::WindowsLink",
    platform_sigs: { "windows" => "sig/ferro/windows_link/native_windows.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].match?(/mingw|mswin/) ? "windows" : "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_windows_link_dylib" => "ext/ferro_windows_link_dylib" },
    smoke: <<~RUBY),
      require "ferro/windows_link"
      # The gem has an extension on Windows alone, which carries windows-link's
      # shared library beside it
      # (gems/windows_link/test/test_windows_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.so\\z/)
      if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_windows_link.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "ferro_windows_link_dylib.dll" }
        abort "no shared library of windows-link beside \#{extension}" unless dylib
        puts "ferro-windows_link \#{Ferro::WindowsLink::VERSION} loads, with windows-link's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses windows-link: \#{native.join(", ")}" unless native.empty?
        puts "ferro-windows_link \#{Ferro::WindowsLink::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "windows_core",
    name: "ferro-windows_core",
    record_number: 101,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[windows],
    crate: "ext/ferro_windows_core",
    extension: "lib/ferro/windows_core/ferro_windows_core",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::WindowsCore",
    platform_sigs: { "windows" => "sig/ferro/windows_core/native_windows.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].match?(/mingw|mswin/) ? "windows" : "any"),
    needs: %w[std rb_sys bytes magnus windows_link],
    library_crates: { "ext/ferro_windows_core_dylib" => "ext/ferro_windows_core_dylib" },
    smoke: <<~RUBY),
      require "ferro/windows_core"
      # The gem has an extension on Windows alone, which carries windows-core's
      # shared library beside it
      # (gems/windows_core/test/test_windows_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.so\\z/)
      if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_windows_core.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "ferro_windows_core_dylib.dll" }
        abort "no shared library of windows-core beside \#{extension}" unless dylib
        puts "ferro-windows_core \#{Ferro::WindowsCore::VERSION} loads, with windows-core's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses windows-core: \#{native.join(", ")}" unless native.empty?
        puts "ferro-windows_core \#{Ferro::WindowsCore::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "futures_io",
    name: "ferro-futures_io",
    record_number: 102,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[linux macos],
    crate: "ext/ferro_futures_io",
    extension: "lib/ferro/futures_io/ferro_futures_io",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::FuturesIo",
    platform_sigs: { "linux" => "sig/ferro/futures_io/native_unix.rbs", "macos" => "sig/ferro/futures_io/native_unix.rbs" },
    platform_probe: %(print case RbConfig::CONFIG["host_os"] when /linux/ then "linux" when /darwin/ then "macos" else "any" end),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_futures_io_dylib" => "ext/ferro_futures_io_dylib" },
    smoke: <<~RUBY),
      require "ferro/futures_io"
      # The gem has an extension on Linux and macOS alone, which carries
      # futures-io's shared library beside it
      # (gems/futures_io/test/test_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux|darwin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_futures_io.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\Alibferro_futures_io_dylib\\.(?:so|dylib)\\z/) }
        abort "no shared library of futures-io beside \#{extension}" unless dylib
        puts "ferro-futures_io \#{Ferro::FuturesIo::VERSION} loads, with futures-io's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses futures-io: \#{native.join(", ")}" unless native.empty?
        puts "ferro-futures_io \#{Ferro::FuturesIo::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "parking",
    name: "ferro-parking",
    record_number: 105,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[linux macos],
    crate: "ext/ferro_parking",
    extension: "lib/ferro/parking/ferro_parking",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Parking",
    platform_sigs: { "linux" => "sig/ferro/parking/native_unix.rbs", "macos" => "sig/ferro/parking/native_unix.rbs" },
    platform_probe: %(print case RbConfig::CONFIG["host_os"] when /linux/ then "linux" when /darwin/ then "macos" else "any" end),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_parking_dylib" => "ext/ferro_parking_dylib" },
    smoke: <<~RUBY),
      require "ferro/parking"
      # The gem has an extension on Linux and macOS alone, which carries
      # parking's shared library beside it
      # (gems/parking/test/test_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux|darwin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_parking.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\Alibferro_parking_dylib\\.(?:so|dylib)\\z/) }
        abort "no shared library of parking beside \#{extension}" unless dylib
        puts "ferro-parking \#{Ferro::Parking::VERSION} loads, with parking's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses parking: \#{native.join(", ")}" unless native.empty?
        puts "ferro-parking \#{Ferro::Parking::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "windows_version",
    name: "ferro-windows_version",
    record_number: 103,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[windows],
    crate: "ext/ferro_windows_version",
    extension: "lib/ferro/windows_version/ferro_windows_version",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::WindowsVersion",
    platform_sigs: { "windows" => "sig/ferro/windows_version/native_windows.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].match?(/mingw|mswin/) ? "windows" : "any"),
    needs: %w[std rb_sys bytes magnus windows_link],
    library_crates: { "ext/ferro_windows_version_dylib" => "ext/ferro_windows_version_dylib" },
    smoke: <<~RUBY),
      require "ferro/windows_version"
      # The gem has an extension on Windows alone, which carries windows-version's
      # shared library beside it
      # (gems/windows_version/test/test_windows_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.so\\z/)
      if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_windows_version.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "ferro_windows_version_dylib.dll" }
        abort "no shared library of windows-version beside \#{extension}" unless dylib
        puts "ferro-windows_version \#{Ferro::WindowsVersion::VERSION} loads, with windows-version's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses windows-version: \#{native.join(", ")}" unless native.empty?
        puts "ferro-windows_version \#{Ferro::WindowsVersion::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "windows_sys",
    name: "ferro-windows_sys",
    record_number: 104,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[windows],
    crate: "ext/ferro_windows_sys",
    extension: "lib/ferro/windows_sys/ferro_windows_sys",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::WindowsSys",
    platform_sigs: { "windows" => "sig/ferro/windows_sys/native_windows.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].match?(/mingw|mswin/) ? "windows" : "any"),
    needs: %w[std rb_sys bytes magnus windows_link],
    library_crates: { "ext/ferro_windows_sys_dylib" => "ext/ferro_windows_sys_dylib" },
    smoke: <<~RUBY),
      require "ferro/windows_sys"
      # The gem has an extension on Windows alone, which carries windows-sys's
      # shared library beside it
      # (gems/windows_sys/test/test_windows_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.so\\z/)
      if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_windows_sys.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "ferro_windows_sys_dylib.dll" }
        abort "no shared library of windows-sys beside \#{extension}" unless dylib
        puts "ferro-windows_sys \#{Ferro::WindowsSys::VERSION} loads, with windows-sys's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses windows-sys: \#{native.join(", ")}" unless native.empty?
        puts "ferro-windows_sys \#{Ferro::WindowsSys::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "windows",
    name: "ferro-windows",
    record_number: 106,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[windows],
    crate: "ext/ferro_windows",
    extension: "lib/ferro/windows/ferro_windows",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Windows",
    platform_sigs: { "windows" => "sig/ferro/windows/native_windows.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].match?(/mingw|mswin/) ? "windows" : "any"),
    needs: %w[std rb_sys bytes magnus windows_link windows_core],
    library_crates: { "ext/ferro_windows_dylib" => "ext/ferro_windows_dylib" },
    smoke: <<~RUBY),
      require "ferro/windows"
      # The gem has an extension on Windows alone, which carries windows's
      # shared library beside it
      # (gems/windows/test/test_windows_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.so\\z/)
      if RbConfig::CONFIG["host_os"].match?(/mingw|mswin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_windows.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "ferro_windows_dylib.dll" }
        abort "no shared library of windows beside \#{extension}" unless dylib
        puts "ferro-windows \#{Ferro::Windows::VERSION} loads, with windows's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses windows: \#{native.join(", ")}" unless native.empty?
        puts "ferro-windows \#{Ferro::Windows::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "parking_lot",
    name: "ferro-parking_lot",
    record_number: 108,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[linux windows],
    crate: "ext/ferro_parking_lot",
    extension: "lib/ferro/parking_lot/ferro_parking_lot",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::ParkingLot",
    platform_sigs: { "linux" => "sig/ferro/parking_lot/native_linux_windows.rbs", "windows" => "sig/ferro/parking_lot/native_linux_windows.rbs" },
    platform_probe: %(print case RbConfig::CONFIG["host_os"] when /linux/ then "linux" when /mingw|mswin/ then "windows" else "any" end),
    needs: %w[std rb_sys bytes magnus cfg_if smallvec libc windows_link],
    library_crates: { "ext/ferro_parking_lot_dylib" => "ext/ferro_parking_lot_dylib" },
    smoke: <<~RUBY),
      require "ferro/parking_lot"
      # The gem has an extension on Linux and Windows alone, which carries parking_lot's
      # shared library beside it
      # (gems/parking_lot/test/test_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.so\\z/)
      if RbConfig::CONFIG["host_os"].match?(/linux|mingw|mswin/)
        extension = native.find { |path| File.basename(path).start_with?("ferro_parking_lot.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_parking_lot_dylib\\.(?:so|dll)\\z/) }
        abort "no shared library of parking_lot beside \#{extension}" unless dylib
        puts "ferro-parking_lot \#{Ferro::ParkingLot::VERSION} loads, with parking_lot's \#{dylib} beside it"
      else
        abort "loaded an extension where no Ferro gem uses parking_lot: \#{native.join(", ")}" unless native.empty?
        puts "ferro-parking_lot \#{Ferro::ParkingLot::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "litemap",
    name: "ferro-litemap",
    record_number: 9,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_litemap",
    extension: "lib/ferro/litemap/ferro_litemap",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Litemap",
    platform_sigs: {},
    platform_probe: %(require "ferro/litemap"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/litemap/docs/contributors/design.md, "A gem that uses
    # ferro-litemap").
    library_crates: { "ext/ferro_litemap_dylib" => "ext/ferro_litemap_dylib" },
    smoke: <<~RUBY),
      require "ferro/litemap"
      # The package carries the library of litemap beside the extension on
      # every system, and macOS loads it from there
      # (gems/litemap/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_litemap.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_litemap_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of litemap beside \#{extension}" unless dylib
      puts "ferro-litemap \#{Ferro::Litemap::VERSION} carries litemap, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "yoke",
    name: "ferro-yoke",
    record_number: 10,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_yoke",
    extension: "lib/ferro/yoke/ferro_yoke",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Yoke",
    platform_sigs: {},
    platform_probe: %(require "ferro/yoke"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/yoke/docs/contributors/design.md, "A gem that uses ferro-yoke").
    library_crates: { "ext/ferro_yoke_dylib" => "ext/ferro_yoke_dylib" },
    smoke: <<~RUBY),
      require "ferro/yoke"
      # Loading the extension loaded yoke's library from beside it, or the
      # require above would have failed (gems/yoke/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_yoke.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_yoke_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of yoke beside \#{extension}" unless dylib
      puts "ferro-yoke \#{Ferro::Yoke::VERSION} loads yoke's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "utf8_iter",
    name: "ferro-utf8_iter",
    record_number: 11,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_utf8_iter",
    extension: "lib/ferro/utf8_iter/ferro_utf8_iter",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Utf8Iter",
    platform_sigs: {},
    platform_probe: %(require "ferro/utf8_iter"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/utf8_iter/docs/contributors/design.md, "A gem that uses
    # ferro-utf8_iter").
    library_crates: { "ext/ferro_utf8_iter_dylib" => "ext/ferro_utf8_iter_dylib" },
    smoke: <<~RUBY),
      require "ferro/utf8_iter"
      # The extension loads only with the shared library of utf8_iter beside
      # it (gems/utf8_iter/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_utf8_iter.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_utf8_iter_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of utf8_iter beside \#{extension}" unless dylib
      puts "ferro-utf8_iter \#{Ferro::Utf8Iter::VERSION} loads utf8_iter, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "unicode_ident",
    name: "ferro-unicode_ident",
    record_number: 34,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_unicode_ident",
    extension: "lib/ferro/unicode_ident/ferro_unicode_ident",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::UnicodeIdent",
    platform_sigs: {},
    platform_probe: %(require "ferro/unicode_ident"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/unicode_ident/docs/contributors/design.md, "A gem that uses
    # ferro-unicode_ident").
    library_crates: { "ext/ferro_unicode_ident_dylib" => "ext/ferro_unicode_ident_dylib" },
    smoke: <<~RUBY),
      require "ferro/unicode_ident"
      # The extension loads only with the shared library of unicode_ident beside
      # it (gems/unicode_ident/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_unicode_ident.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_unicode_ident_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of unicode_ident beside \#{extension}" unless dylib
      puts "ferro-unicode_ident \#{Ferro::UnicodeIdent::VERSION} loads unicode_ident, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "proc_macro2",
    name: "ferro-proc_macro2",
    record_number: 35,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_proc_macro2",
    extension: "lib/ferro/proc_macro2/ferro_proc_macro2",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::ProcMacro2",
    platform_sigs: {},
    platform_probe: %(require "ferro/proc_macro2"; print "any"),
    needs: %w[std rb_sys bytes magnus unicode_ident],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/proc_macro2/docs/contributors/design.md, "A gem that uses
    # ferro-proc_macro2").
    library_crates: { "ext/ferro_proc_macro2_dylib" => "ext/ferro_proc_macro2_dylib" },
    smoke: <<~RUBY),
      require "ferro/proc_macro2"
      # The extension loads only with the shared library of proc_macro2 beside
      # it (gems/proc_macro2/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_proc_macro2.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_proc_macro2_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of proc_macro2 beside \#{extension}" unless dylib
      puts "ferro-proc_macro2 \#{Ferro::ProcMacro2::VERSION} loads proc_macro2, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "icu_properties_data",
    name: "ferro-icu_properties_data",
    record_number: 12,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_icu_properties_data",
    extension: "lib/ferro/icu_properties_data/ferro_icu_properties_data",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::IcuPropertiesData",
    platform_sigs: {},
    platform_probe: %(require "ferro/icu_properties_data"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/icu_properties_data/docs/contributors/design.md, "A gem that
    # uses ferro-icu_properties_data").
    library_crates: { "ext/ferro_icu_properties_data_dylib" => "ext/ferro_icu_properties_data_dylib" },
    smoke: <<~RUBY),
      require "ferro/icu_properties_data"
      # The package carries the library of icu_properties_data beside the
      # extension on every system, and macOS loads it from there
      # (gems/icu_properties_data/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_properties_data.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_icu_properties_data_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of icu_properties_data beside \#{extension}" unless dylib
      puts "ferro-icu_properties_data \#{Ferro::IcuPropertiesData::VERSION} carries icu_properties_data, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "zerovec",
    name: "ferro-zerovec",
    record_number: 13,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_zerovec",
    extension: "lib/ferro/zerovec/ferro_zerovec",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Zerovec",
    platform_sigs: {},
    platform_probe: %(require "ferro/zerovec"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/zerovec/docs/contributors/design.md, "A gem that uses ferro-zerovec").
    library_crates: { "ext/ferro_zerovec_dylib" => "ext/ferro_zerovec_dylib" },
    smoke: <<~RUBY),
      require "ferro/zerovec"
      # Loading the extension loaded zerovec's library from beside it, or the
      # require above would have failed (gems/zerovec/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_zerovec.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_zerovec_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of zerovec beside \#{extension}" unless dylib
      puts "ferro-zerovec \#{Ferro::Zerovec::VERSION} loads zerovec's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "zerotrie",
    name: "ferro-zerotrie",
    record_number: 14,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_zerotrie",
    extension: "lib/ferro/zerotrie/ferro_zerotrie",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Zerotrie",
    platform_sigs: {},
    platform_probe: %(require "ferro/zerotrie"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom litemap yoke zerovec],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/zerotrie/docs/contributors/design.md, "A gem that uses
    # ferro-zerotrie").
    library_crates: { "ext/ferro_zerotrie_dylib" => "ext/ferro_zerotrie_dylib" },
    smoke: <<~RUBY),
      require "ferro/zerotrie"
      # Loading the extension loaded zerotrie's library from beside it, or the
      # require above would have failed (gems/zerotrie/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_zerotrie.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_zerotrie_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of zerotrie beside \#{extension}" unless dylib
      puts "ferro-zerotrie \#{Ferro::Zerotrie::VERSION} loads zerotrie's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "tinystr",
    name: "ferro-tinystr",
    record_number: 15,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_tinystr",
    extension: "lib/ferro/tinystr/ferro_tinystr",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Tinystr",
    platform_sigs: {},
    platform_probe: %(require "ferro/tinystr"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke zerovec],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/tinystr/docs/contributors/design.md, "A gem that uses ferro-tinystr").
    library_crates: { "ext/ferro_tinystr_dylib" => "ext/ferro_tinystr_dylib" },
    smoke: <<~RUBY),
      require "ferro/tinystr"
      # Loading the extension loaded tinystr's library from beside it, or the
      # require above would have failed (gems/tinystr/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_tinystr.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_tinystr_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of tinystr beside \#{extension}" unless dylib
      puts "ferro-tinystr \#{Ferro::Tinystr::VERSION} loads tinystr's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "potential_utf",
    name: "ferro-potential_utf",
    record_number: 16,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_potential_utf",
    extension: "lib/ferro/potential_utf/ferro_potential_utf",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::PotentialUtf",
    platform_sigs: {},
    platform_probe: %(require "ferro/potential_utf"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke zerovec writeable],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/potential_utf/docs/contributors/design.md, "A gem that uses ferro-potential_utf").
    library_crates: { "ext/ferro_potential_utf_dylib" => "ext/ferro_potential_utf_dylib" },
    smoke: <<~RUBY),
      require "ferro/potential_utf"
      # Loading the extension loaded potential_utf's library from beside it, or the
      # require above would have failed (gems/potential_utf/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_potential_utf.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_potential_utf_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of potential_utf beside \#{extension}" unless dylib
      puts "ferro-potential_utf \#{Ferro::PotentialUtf::VERSION} loads potential_utf's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "memchr",
    name: "ferro-memchr",
    record_number: 38,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_memchr",
    extension: "lib/ferro/memchr/ferro_memchr",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Memchr",
    platform_sigs: {},
    platform_probe: %(require "ferro/memchr"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/memchr/docs/contributors/design.md, "A gem that uses
    # ferro-memchr").
    library_crates: { "ext/ferro_memchr_dylib" => "ext/ferro_memchr_dylib" },
    smoke: <<~RUBY),
      require "ferro/memchr"
      # The extension loads only with the shared library of memchr beside
      # it (gems/memchr/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_memchr.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_memchr_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of memchr beside \#{extension}" unless dylib
      puts "ferro-memchr \#{Ferro::Memchr::VERSION} loads memchr, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "either",
    name: "ferro-either",
    record_number: 39,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_either",
    extension: "lib/ferro/either/ferro_either",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Either",
    platform_sigs: {},
    platform_probe: %(require "ferro/either"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_either_dylib" => "ext/ferro_either_dylib" },
    smoke: <<~RUBY),
      require "ferro/either"
      # A gem that uses either's shared library records it on macOS
      # (gems/either/docs/contributors/design.md, "Where the library is
      # found"), so the package carries it beside the extension.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_either.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_either_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of either beside \#{extension}" unless dylib
      puts "ferro-either \#{Ferro::Either::VERSION} loads, with either's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "num_traits",
    name: "ferro-num_traits",
    record_number: 42,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_num_traits",
    extension: "lib/ferro/num_traits/ferro_num_traits",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::NumTraits",
    platform_sigs: {},
    platform_probe: %(require "ferro/num_traits"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_num_traits_dylib" => "ext/ferro_num_traits_dylib" },
    smoke: <<~RUBY),
      require "ferro/num_traits"
      # The extension loads only with the shared library of num-traits beside
      # it (gems/num_traits/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_num_traits.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_num_traits_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of num-traits beside \#{extension}" unless dylib
      puts "ferro-num_traits \#{Ferro::NumTraits::VERSION} loads num-traits, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "serde_core",
    name: "ferro-serde_core",
    record_number: 43,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_serde_core",
    extension: "lib/ferro/serde_core/ferro_serde_core",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::SerdeCore",
    platform_sigs: {},
    platform_probe: %(require "ferro/serde_core"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_serde_core_dylib" => "ext/ferro_serde_core_dylib" },
    smoke: <<~RUBY),
      require "ferro/serde_core"
      # The extension loads only with the shared library of serde_core beside
      # it (gems/serde_core/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_serde_core.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_serde_core_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of serde_core beside \#{extension}" unless dylib
      puts "ferro-serde_core \#{Ferro::SerdeCore::VERSION} loads serde_core, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "serde",
    name: "ferro-serde",
    record_number: 73,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_serde",
    extension: "lib/ferro/serde/ferro_serde",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Serde",
    platform_sigs: {},
    platform_probe: %(require "ferro/serde"; print "any"),
    needs: %w[std rb_sys bytes magnus serde_core],
    library_crates: { "ext/ferro_serde_dylib" => "ext/ferro_serde_dylib" },
    smoke: <<~RUBY),
      require "ferro/serde"
      # The extension loads only with the shared library of serde beside
      # it (gems/serde/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_serde.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_serde_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of serde beside \#{extension}" unless dylib
      puts "ferro-serde \#{Ferro::Serde::VERSION} loads serde, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "winnow",
    name: "ferro-winnow",
    record_number: 92,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_winnow",
    extension: "lib/ferro/winnow/ferro_winnow",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Winnow",
    platform_sigs: {},
    platform_probe: %(require "ferro/winnow"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_winnow_dylib" => "ext/ferro_winnow_dylib" },
    smoke: <<~RUBY),
      require "ferro/winnow"
      # The extension loads only with the shared library of winnow beside
      # it (gems/winnow/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_winnow.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_winnow_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of winnow beside \#{extension}" unless dylib
      puts "ferro-winnow \#{Ferro::Winnow::VERSION} loads winnow, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "unicode_width",
    name: "ferro-unicode_width",
    record_number: 94,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_unicode_width",
    extension: "lib/ferro/unicode_width/ferro_unicode_width",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::UnicodeWidth",
    platform_sigs: {},
    platform_probe: %(require "ferro/unicode_width"; print "any"),
    needs: %w[std rb_sys bytes magnus],
    library_crates: { "ext/ferro_unicode_width_dylib" => "ext/ferro_unicode_width_dylib" },
    smoke: <<~RUBY),
      require "ferro/unicode_width"
      # The extension loads only with the shared library of unicode-width beside
      # it (gems/unicode_width/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_unicode_width.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_unicode_width_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of unicode-width beside \#{extension}" unless dylib
      puts "ferro-unicode_width \#{Ferro::UnicodeWidth::VERSION} loads unicode-width, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "miette",
    name: "ferro-miette",
    record_number: 97,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_miette",
    extension: "lib/ferro/miette/ferro_miette",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Miette",
    platform_sigs: {},
    platform_probe: %(require "ferro/miette"; print "any"),
    needs: %w[std rb_sys bytes magnus cfg_if unicode_width],
    library_crates: { "ext/ferro_miette_dylib" => "ext/ferro_miette_dylib" },
    smoke: <<~RUBY),
      require "ferro/miette"
      # The extension loads only with the shared library of miette beside
      # it (gems/miette/test/test_linking.rb), so the package carries the
      # library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_miette.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_miette_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of miette beside \#{extension}" unless dylib
      puts "ferro-miette \#{Ferro::Miette::VERSION} loads miette, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "regex",
    name: "ferro-regex",
    record_number: 17,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_regex",
    extension: "lib/ferro/regex/ferro_regex",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Regex",
    platform_sigs: {},
    platform_probe: %(require "ferro/regex"; print "any"),
    needs: %w[std rb_sys bytes magnus memchr],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/regex/docs/contributors/design.md, "A gem that uses ferro-regex").
    library_crates: { "ext/ferro_regex_dylib" => "ext/ferro_regex_dylib" },
    smoke: <<~RUBY),
      require "ferro/regex"
      # Loading the extension loaded regex's library from beside it, or the
      # require above would have failed (gems/regex/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_regex.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_regex_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of regex beside \#{extension}" unless dylib
      puts "ferro-regex \#{Ferro::Regex::VERSION} loads regex's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "icu_locale_core",
    name: "ferro-icu_locale_core",
    record_number: 18,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_icu_locale_core",
    extension: "lib/ferro/icu_locale_core/ferro_icu_locale_core",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::IcuLocaleCore",
    platform_sigs: {},
    platform_probe: %(require "ferro/icu_locale_core"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke zerovec tinystr litemap writeable],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/icu_locale_core/docs/contributors/design.md, "A gem that uses ferro-icu_locale_core").
    library_crates: { "ext/ferro_icu_locale_core_dylib" => "ext/ferro_icu_locale_core_dylib" },
    smoke: <<~RUBY),
      require "ferro/icu_locale_core"
      # Loading the extension loaded icu_locale_core's library from beside it, or the
      # require above would have failed (gems/icu_locale_core/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_locale_core.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_icu_locale_core_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of icu_locale_core beside \#{extension}" unless dylib
      puts "ferro-icu_locale_core \#{Ferro::IcuLocaleCore::VERSION} loads icu_locale_core's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "icu_collections",
    name: "ferro-icu_collections",
    record_number: 19,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_icu_collections",
    extension: "lib/ferro/icu_collections/ferro_icu_collections",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::IcuCollections",
    platform_sigs: {},
    platform_probe: %(require "ferro/icu_collections"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke zerovec writeable potential_utf utf8_iter],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/icu_collections/docs/contributors/design.md, "A gem that uses ferro-icu_collections").
    library_crates: { "ext/ferro_icu_collections_dylib" => "ext/ferro_icu_collections_dylib" },
    smoke: <<~RUBY),
      require "ferro/icu_collections"
      # Loading the extension loaded icu_collections's library from beside it, or the
      # require above would have failed (gems/icu_collections/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_collections.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_icu_collections_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of icu_collections beside \#{extension}" unless dylib
      puts "ferro-icu_collections \#{Ferro::IcuCollections::VERSION} loads icu_collections's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "icu_provider",
    name: "ferro-icu_provider",
    record_number: 20,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_icu_provider",
    extension: "lib/ferro/icu_provider/ferro_icu_provider",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::IcuProvider",
    platform_sigs: {},
    platform_probe: %(require "ferro/icu_provider"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke zerovec tinystr litemap writeable zerotrie icu_locale_core],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/icu_provider/docs/contributors/design.md, "A gem that uses ferro-icu_provider").
    library_crates: { "ext/ferro_icu_provider_dylib" => "ext/ferro_icu_provider_dylib" },
    smoke: <<~RUBY),
      require "ferro/icu_provider"
      # Loading the extension loaded icu_provider's library from beside it, or the
      # require above would have failed (gems/icu_provider/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_provider.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_icu_provider_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of icu_provider beside \#{extension}" unless dylib
      puts "ferro-icu_provider \#{Ferro::IcuProvider::VERSION} loads icu_provider's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "icu_properties",
    name: "ferro-icu_properties",
    record_number: 21,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_icu_properties",
    extension: "lib/ferro/icu_properties/ferro_icu_properties",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::IcuProperties",
    platform_sigs: {},
    platform_probe: %(require "ferro/icu_properties"; print "any"),
    needs: %w[std rb_sys bytes magnus stable_deref_trait zerofrom yoke zerovec tinystr litemap writeable zerotrie icu_locale_core potential_utf utf8_iter icu_collections icu_provider icu_properties_data],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/icu_properties/docs/contributors/design.md, "A gem that uses
    # ferro-icu_properties").
    library_crates: { "ext/ferro_icu_properties_dylib" => "ext/ferro_icu_properties_dylib" },
    smoke: <<~RUBY),
      require "ferro/icu_properties"
      # Loading the extension loaded icu_properties's library from beside it, or the
      # require above would have failed (gems/icu_properties/test/test_linking.rb).
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_icu_properties.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_icu_properties_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of icu_properties beside \#{extension}" unless dylib
      puts "ferro-icu_properties \#{Ferro::IcuProperties::VERSION} loads icu_properties's \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "objc2",
    name: "ferro-objc2",
    record_number: 53,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_objc2",
    extension: "lib/ferro/objc2/ferro_objc2",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Objc2",
    platform_sigs: { "macos" => "sig/ferro/objc2/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/objc2/docs/contributors/design.md, "A gem that uses
    # ferro-objc2").
    library_crates: { "ext/ferro_objc2_dylib" => "ext/ferro_objc2_dylib" },
    smoke: <<~RUBY),
      require "ferro/objc2"
      # The gem has an extension on macOS alone, which loads only with
      # objc2's shared library beside it
      # (gems/objc2/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_objc2.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_objc2_dylib.dylib" }
        abort "no shared library of objc2 beside \#{extension}" unless dylib
        puts "ferro-objc2 \#{Ferro::Objc2::VERSION} loads objc2, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses objc2: \#{native.join(", ")}" unless native.empty?
        puts "ferro-objc2 \#{Ferro::Objc2::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "block2",
    name: "ferro-block2",
    record_number: 54,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_block2",
    extension: "lib/ferro/block2/ferro_block2",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Block2",
    platform_sigs: { "macos" => "sig/ferro/block2/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/block2/docs/contributors/design.md, "A gem that uses
    # ferro-block2").
    library_crates: { "ext/ferro_block2_dylib" => "ext/ferro_block2_dylib" },
    smoke: <<~RUBY),
      require "ferro/block2"
      # The gem has an extension on macOS alone, which loads only with
      # block2's shared library beside it
      # (gems/block2/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_block2.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_block2_dylib.dylib" }
        abort "no shared library of block2 beside \#{extension}" unless dylib
        puts "ferro-block2 \#{Ferro::Block2::VERSION} loads block2, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses block2: \#{native.join(", ")}" unless native.empty?
        puts "ferro-block2 \#{Ferro::Block2::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "dispatch2",
    name: "ferro-dispatch2",
    record_number: 61,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_dispatch2",
    extension: "lib/ferro/dispatch2/ferro_dispatch2",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Dispatch2",
    platform_sigs: { "macos" => "sig/ferro/dispatch2/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/dispatch2/docs/contributors/design.md, "A gem that uses
    # ferro-dispatch2").
    library_crates: { "ext/ferro_dispatch2_dylib" => "ext/ferro_dispatch2_dylib" },
    smoke: <<~RUBY),
      require "ferro/dispatch2"
      # The gem has an extension on macOS alone, which loads only with
      # dispatch2's shared library beside it
      # (gems/dispatch2/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_dispatch2.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_dispatch2_dylib.dylib" }
        abort "no shared library of dispatch2 beside \#{extension}" unless dylib
        puts "ferro-dispatch2 \#{Ferro::Dispatch2::VERSION} loads dispatch2, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses dispatch2: \#{native.join(", ")}" unless native.empty?
        puts "ferro-dispatch2 \#{Ferro::Dispatch2::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "objc2_core_foundation",
    name: "ferro-objc2_core_foundation",
    record_number: 62,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_objc2_core_foundation",
    extension: "lib/ferro/objc2_core_foundation/ferro_objc2_core_foundation",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Objc2CoreFoundation",
    platform_sigs: { "macos" => "sig/ferro/objc2_core_foundation/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags dispatch2],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/objc2_core_foundation/docs/contributors/design.md, "A gem that uses
    # ferro-objc2_core_foundation").
    library_crates: { "ext/ferro_objc2_core_foundation_dylib" => "ext/ferro_objc2_core_foundation_dylib" },
    smoke: <<~RUBY),
      require "ferro/objc2_core_foundation"
      # The gem has an extension on macOS alone, which loads only with
      # objc2-core-foundation's shared library beside it
      # (gems/objc2_core_foundation/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_objc2_core_foundation.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_objc2_core_foundation_dylib.dylib" }
        abort "no shared library of objc2-core-foundation beside \#{extension}" unless dylib
        puts "ferro-objc2_core_foundation \#{Ferro::Objc2CoreFoundation::VERSION} loads objc2-core-foundation, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses objc2-core-foundation: \#{native.join(", ")}" unless native.empty?
        puts "ferro-objc2_core_foundation \#{Ferro::Objc2CoreFoundation::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "objc2_foundation",
    name: "ferro-objc2_foundation",
    record_number: 71,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_objc2_foundation",
    extension: "lib/ferro/objc2_foundation/ferro_objc2_foundation",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Objc2Foundation",
    platform_sigs: { "macos" => "sig/ferro/objc2_foundation/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags dispatch2 objc2_core_foundation],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/objc2_foundation/docs/contributors/design.md, "A gem that uses
    # ferro-objc2_foundation").
    library_crates: { "ext/ferro_objc2_foundation_dylib" => "ext/ferro_objc2_foundation_dylib" },
    smoke: <<~RUBY),
      require "ferro/objc2_foundation"
      # The gem has an extension on macOS alone, which loads only with
      # objc2-foundation's shared library beside it
      # (gems/objc2_foundation/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_objc2_foundation.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_objc2_foundation_dylib.dylib" }
        abort "no shared library of objc2-foundation beside \#{extension}" unless dylib
        puts "ferro-objc2_foundation \#{Ferro::Objc2Foundation::VERSION} loads objc2-foundation, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses objc2-foundation: \#{native.join(", ")}" unless native.empty?
        puts "ferro-objc2_foundation \#{Ferro::Objc2Foundation::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "objc2_core_graphics",
    name: "ferro-objc2_core_graphics",
    record_number: 72,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_objc2_core_graphics",
    extension: "lib/ferro/objc2_core_graphics/ferro_objc2_core_graphics",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Objc2CoreGraphics",
    platform_sigs: { "macos" => "sig/ferro/objc2_core_graphics/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags dispatch2 objc2_core_foundation],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/objc2_core_graphics/docs/contributors/design.md, "A gem that uses
    # ferro-objc2_core_graphics").
    library_crates: { "ext/ferro_objc2_core_graphics_dylib" => "ext/ferro_objc2_core_graphics_dylib" },
    smoke: <<~RUBY),
      require "ferro/objc2_core_graphics"
      # The gem has an extension on macOS alone, which loads only with
      # objc2-core-graphics's shared library beside it
      # (gems/objc2_core_graphics/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_objc2_core_graphics.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_objc2_core_graphics_dylib.dylib" }
        abort "no shared library of objc2-core-graphics beside \#{extension}" unless dylib
        puts "ferro-objc2_core_graphics \#{Ferro::Objc2CoreGraphics::VERSION} loads objc2-core-graphics, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses objc2-core-graphics: \#{native.join(", ")}" unless native.empty?
        puts "ferro-objc2_core_graphics \#{Ferro::Objc2CoreGraphics::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "objc2_uniform_type_identifiers",
    name: "ferro-objc2_uniform_type_identifiers",
    record_number: 91,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_objc2_uniform_type_identifiers",
    extension: "lib/ferro/objc2_uniform_type_identifiers/ferro_objc2_uniform_type_identifiers",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Objc2UniformTypeIdentifiers",
    platform_sigs: { "macos" => "sig/ferro/objc2_uniform_type_identifiers/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags dispatch2 objc2_core_foundation objc2_foundation],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/objc2_uniform_type_identifiers/docs/contributors/design.md, "A gem that uses
    # ferro-objc2_uniform_type_identifiers").
    library_crates: { "ext/ferro_objc2_uniform_type_identifiers_dylib" => "ext/ferro_objc2_uniform_type_identifiers_dylib" },
    smoke: <<~RUBY),
      require "ferro/objc2_uniform_type_identifiers"
      # The gem has an extension on macOS alone, which loads only with
      # objc2-uniform-type-identifiers's shared library beside it
      # (gems/objc2_uniform_type_identifiers/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_objc2_uniform_type_identifiers.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_objc2_uniform_type_identifiers_dylib.dylib" }
        abort "no shared library of objc2-uniform-type-identifiers beside \#{extension}" unless dylib
        puts "ferro-objc2_uniform_type_identifiers \#{Ferro::Objc2UniformTypeIdentifiers::VERSION} loads objc2-uniform-type-identifiers, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses objc2-uniform-type-identifiers: \#{native.join(", ")}" unless native.empty?
        puts "ferro-objc2_uniform_type_identifiers \#{Ferro::Objc2UniformTypeIdentifiers::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "objc2_app_kit",
    name: "ferro-objc2_app_kit",
    record_number: 93,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_objc2_app_kit",
    extension: "lib/ferro/objc2_app_kit/ferro_objc2_app_kit",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Objc2AppKit",
    platform_sigs: { "macos" => "sig/ferro/objc2_app_kit/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags dispatch2 objc2_core_foundation objc2_foundation objc2_core_graphics objc2_uniform_type_identifiers],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/objc2_app_kit/docs/contributors/design.md, "A gem that uses
    # ferro-objc2_app_kit").
    library_crates: { "ext/ferro_objc2_app_kit_dylib" => "ext/ferro_objc2_app_kit_dylib" },
    smoke: <<~RUBY),
      require "ferro/objc2_app_kit"
      # The gem has an extension on macOS alone, which loads only with
      # objc2-app-kit's shared library beside it
      # (gems/objc2_app_kit/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_objc2_app_kit.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_objc2_app_kit_dylib.dylib" }
        abort "no shared library of objc2-app-kit beside \#{extension}" unless dylib
        puts "ferro-objc2_app_kit \#{Ferro::Objc2AppKit::VERSION} loads objc2-app-kit, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses objc2-app-kit: \#{native.join(", ")}" unless native.empty?
        puts "ferro-objc2_app_kit \#{Ferro::Objc2AppKit::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "core_foundation_sys",
    name: "ferro-core_foundation_sys",
    record_number: 95,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    built_on: %w[macos],
    crate: "ext/ferro_core_foundation_sys",
    extension: "lib/ferro/core_foundation_sys/ferro_core_foundation_sys",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::CoreFoundationSys",
    platform_sigs: { "macos" => "sig/ferro/core_foundation_sys/native_macos.rbs" },
    platform_probe: %(print RbConfig::CONFIG["host_os"].include?("darwin") ? "macos" : "any"),
    needs: %w[std rb_sys bytes magnus],
    # A wrapped type defined in the library crate would be a symbol whose
    # name Cargo hashes with the crate's path in a workspace, so a gem that
    # uses the library holds the crate at the path it has here
    # (gems/core_foundation_sys/docs/contributors/design.md, "A gem that uses
    # ferro-core_foundation_sys").
    library_crates: { "ext/ferro_core_foundation_sys_dylib" => "ext/ferro_core_foundation_sys_dylib" },
    smoke: <<~RUBY),
      require "ferro/core_foundation_sys"
      # The gem has an extension on macOS alone, which loads only with
      # core-foundation-sys's shared library beside it
      # (gems/core_foundation_sys/test/test_macos_linking.rb), so the package carries the
      # library there.
      native = $LOADED_FEATURES.grep(/ferro_\\w+\\.(?:bundle|so)\\z/)
      if RbConfig::CONFIG["host_os"].include?("darwin")
        extension = native.find { |path| File.basename(path).start_with?("ferro_core_foundation_sys.") }
        abort "the extension did not load" unless extension
        dylib = Dir.children(File.dirname(extension)).find { |name| name == "libferro_core_foundation_sys_dylib.dylib" }
        abort "no shared library of core-foundation-sys beside \#{extension}" unless dylib
        puts "ferro-core_foundation_sys \#{Ferro::CoreFoundationSys::VERSION} loads core-foundation-sys, \#{dylib}"
      else
        abort "loaded an extension where no Ferro gem uses core-foundation-sys: \#{native.join(", ")}" unless native.empty?
        puts "ferro-core_foundation_sys \#{Ferro::CoreFoundationSys::VERSION} loads no extension here"
      end
    RUBY
  FerroGem.new(
    short_name: "image",
    name: "ferro-image",
    record_number: 109,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_image",
    extension: "lib/ferro/image/ferro_image",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Image",
    platform_sigs: {},
    platform_probe: %(require "ferro/image"; print "any"),
    needs: %w[std rb_sys bytes magnus bitflags cfg_if crossbeam_utils either num_traits smallvec],
    library_crates: { "ext/ferro_image_dylib" => "ext/ferro_image_dylib" },
    smoke: <<~RUBY),
      require "ferro/image"
      # The extension loads only with the shared library of image beside it
      # (gems/image/test/test_linking.rb), so the package carries the library
      # there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_image.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_image_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of image beside \#{extension}" unless dylib
      puts "ferro-image \#{Ferro::Image::VERSION} loads, with image's \#{dylib} beside it"
    RUBY
  FerroGem.new(
    short_name: "arboard",
    name: "ferro-arboard",
    record_number: 22,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    crate: "ext/ferro_arboard",
    extension: "lib/ferro/arboard/ferro_arboard",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Arboard",
    needs: %w[
      std
      rb_sys
      bytes
      magnus
      bitflags
      cfg_if
      num_traits
      log
      percent_encoding
      memchr
      thiserror
      libc
      smallvec
      crossbeam_utils
      either
      image
      windows_link
      windows_sys
      rustix
      x11rb
      parking_lot
      objc2
      block2
      dispatch2
      objc2_core_foundation
      objc2_foundation
      objc2_core_graphics
      objc2_uniform_type_identifiers
      objc2_app_kit
    ],
    # The library holds the wrapped clipboard, and links ferro_arboard_core,
    # whose symbols' names Cargo hashes with each crate's path in a workspace,
    # so a gem that uses the library holds both crates at the paths they have
    # here (gems/arboard/docs/contributors/design.md, "A gem that uses
    # ferro-arboard").
    library_crates: {
      "ext/ferro_arboard_core" => "ext/ferro_arboard_core",
      "ext/ferro_arboard_dylib" => "ext/ferro_arboard_dylib",
    },
    platform_sigs: {
      "linux" => %w[sig/ferro/arboard/linux.rbs sig/ferro/arboard/internal_linux.rbs sig/ferro/arboard/native_linux.rbs],
      "macos" => "sig/ferro/arboard/apple.rbs",
      "windows" => "sig/ferro/arboard/windows.rbs",
    },
    platform_probe: %(require "ferro/arboard"; print Ferro::Arboard.const_get(:PLATFORM)),
    test_hooks: true,
    # arboard's Wayland data-control clipboard, which arboard leaves off and
    # which changes the clipboard a Ruby caller reaches on a Wayland session
    # (gems/arboard/docs/contributors/design.md, "Dependencies and Cargo
    # features").
    option_sets: { "wayland-data-control" => %w[--features=wayland-data-control] },
    option_platforms: { "wayland-data-control" => %w[linux] },
    smoke: <<~RUBY),
      require "ferro/arboard"
      # The features the package was built with (FERRO_OPTIONS names the
      # option set the check installed).
      chosen = ENV.fetch("FERRO_OPTIONS", "")[/(?<=arboard:)[^,]+/]
      features = { nil => [], "wayland-data-control" => %w[wayland-data-control] }.fetch(chosen)
      abort "built with \#{Ferro::Arboard::FEATURES}, not \#{features}" unless Ferro::Arboard::FEATURES == features
      # The extension loads only with arboard's shared library beside it
      # (gems/arboard/test/test_linking.rb), so the package carries it there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_arboard.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_arboard_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of arboard beside \#{extension}" unless dylib
      # An installed gem's build records its features beside the extension,
      # where a gem that uses arboard's library reads them; the fast check's
      # unpacked gem has had no build.
      if (installed = Gem.loaded_specs["ferro-arboard"])
        recorded = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-arboard", installed.full_gem_path).names
        abort "recorded \#{recorded}, not \#{features}" unless recorded == features
      end
      %i[get_text set_text set_html get_image set_image clear clear_with get set].each do |name|
        abort "Clipboard lacks \#{name}" unless Ferro::Arboard::Clipboard.method_defined?(name)
      end
      # The extension proves it loads and runs arboard's code by formatting
      # arboard's Debug texts, as the debug methods do through Native. A
      # Clipboard would open the desktop of whoever runs the check, which only
      # the desktop tests may do.
      error = Ferro::Arboard::Error::ContentNotAvailable.new.debug
      abort "ContentNotAvailable debugs as \#{error.inspect}" unless error.start_with?('ContentNotAvailable - "')
      pixel = Ferro::Arboard::ImageData.new(width: 1, height: 1, bytes: "\\xFF\\x00\\x00\\xFF".b).debug
      abort "an ImageData debugs as \#{pixel.inspect}" unless pixel == "ImageData { width: 1, height: 1, bytes: [255, 0, 0, 255] }"
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::Arboard.const_get(:Native).const_defined?(:TEST_HOOKS)
      puts "ferro-arboard \#{Ferro::Arboard::VERSION} loads its extension"
    RUBY
  FerroGem.new(
    short_name: "raw_window_handle",
    name: "ferro-raw_window_handle",
    record_number: 110,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_raw_window_handle",
    extension: "lib/ferro/raw_window_handle/ferro_raw_window_handle",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::RawWindowHandle",
    platform_sigs: { "macos" => "sig/ferro/raw_window_handle/appkit.rbs" },
    platform_probe: %(require "ferro/raw_window_handle"; print Ferro::RawWindowHandle.const_get(:PLATFORM)),
    needs: %w[std rb_sys bytes magnus objc2 block2 libc bitflags dispatch2],
    # The library links ferro_raw_window_handle_core, whose symbols' names
    # Cargo hashes with the crate's path in a workspace, so a gem that uses
    # the library holds both crates at the paths they have here
    # (gems/raw_window_handle/docs/contributors/design.md, "A gem that uses
    # ferro-raw_window_handle").
    library_crates: {
      "ext/ferro_raw_window_handle_dylib" => "ext/ferro_raw_window_handle_dylib",
      "ext/ferro_raw_window_handle_core" => "ext/ferro_raw_window_handle_core",
    },
    smoke: <<~RUBY),
      require "ferro/raw_window_handle"
      # The extension loads only with raw-window-handle's shared library
      # beside it (gems/raw_window_handle/test/test_linking.rb), so the
      # package carries the library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_raw_window_handle.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_raw_window_handle_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of raw-window-handle beside \#{extension}" unless dylib
      handle = Ferro::RawWindowHandle::RawWindowHandle.from(Ferro::RawWindowHandle::Win32WindowHandle.new(7))
      text = "Win32(Win32WindowHandle { hwnd: 7, hinstance: None })"
      abort "raw-window-handle did not write the handle: \#{handle.debug}" unless handle.debug == text
      puts "ferro-raw_window_handle \#{Ferro::RawWindowHandle::VERSION} loads raw-window-handle, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "dpi",
    name: "ferro-dpi",
    record_number: 111,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_dpi",
    extension: "lib/ferro/dpi/ferro_dpi",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Dpi",
    platform_sigs: {},
    platform_probe: %(require "ferro/dpi"; print Ferro::Dpi.const_get(:PLATFORM)),
    needs: %w[std rb_sys bytes magnus],
    # The library links ferro_dpi_core, whose symbols' names Cargo hashes
    # with the crate's path in a workspace, so a gem that uses the library
    # holds both crates at the paths they have here
    # (gems/dpi/docs/contributors/design.md, "A gem that uses ferro-dpi").
    library_crates: {
      "ext/ferro_dpi_dylib" => "ext/ferro_dpi_dylib",
      "ext/ferro_dpi_core" => "ext/ferro_dpi_core",
    },
    smoke: <<~RUBY),
      require "ferro/dpi"
      # The extension loads only with dpi's shared library beside it
      # (gems/dpi/test/test_linking.rb), so the package carries the library
      # there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_dpi.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_dpi_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of dpi beside \#{extension}" unless dylib
      size = Ferro::Dpi::LogicalSize.new(400.0, 300.0).to_physical(:u32, 2.0)
      text = "PhysicalSize { width: 800, height: 600 }"
      abort "dpi did not convert the size: \#{size.debug}" unless size.debug == text
      puts "ferro-dpi \#{Ferro::Dpi::VERSION} loads dpi, \#{dylib}"
    RUBY
  FerroGem.new(
    short_name: "rfd",
    name: "ferro-rfd",
    record_number: 23,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    crate: "ext/ferro_rfd",
    extension: "lib/ferro/rfd/ferro_rfd",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Rfd",
    needs: %w[std rb_sys bytes magnus log percent_encoding bitflags cfg_if libc rustix smallvec memchr futures_core futures_io pin_project_lite objc2 block2 dispatch2 objc2_core_foundation objc2_foundation objc2_core_graphics objc2_uniform_type_identifiers objc2_app_kit windows_link windows_sys raw_window_handle],
    # The library holds the wrapped future, and links ferro_rfd_core, whose
    # symbols' names Cargo hashes with each crate's path in a workspace, so a
    # gem that uses the library holds both crates at the paths they have here
    # (gems/rfd/docs/contributors/design.md, "A gem that uses ferro-rfd").
    library_crates: {
      "ext/ferro_rfd_core" => "ext/ferro_rfd_core",
      "ext/ferro_rfd_dylib" => "ext/ferro_rfd_dylib",
    },
    platform_sigs: {
      "macos" => "sig/ferro/rfd/apple.rbs",
    },
    platform_probe: %(require "ferro/rfd"; print Ferro::Rfd.const_get(:PLATFORM)),
    # rfd's other Linux backends, which exclude its default portal, the
    # portal without Wayland, and Windows' task dialogs
    # (gems/rfd/docs/contributors/design.md, "Backends and Cargo features").
    option_sets: {
      "gtk3" => %w[--no-default-features --features=gtk3],
      "gtk4" => %w[--no-default-features --features=gtk4],
      "xdg-portal" => %w[--no-default-features --features=xdg-portal],
      "common-controls-v6" => %w[--features=common-controls-v6],
    },
    option_platforms: { "gtk3" => %w[linux], "gtk4" => %w[linux], "xdg-portal" => %w[linux], "common-controls-v6" => %w[windows] },
    unlinted_sets: %w[gtk3 gtk4 xdg-portal],
    smoke: <<~RUBY),
      require "ferro/rfd"
      # Every dialog waits for a person, so the smoke test shows none. It
      # replays a builder through rfd (its Debug text), which proves the
      # extension loads and reaches the crate, checks the features it was
      # built with (FERRO_OPTIONS names the option set the check installed),
      # and on Linux refuses, in an async dialog's terminal method, what the
      # backend built would panic on: a filter for the portal, a title for
      # GTK3. An async dialog's terminal method opens nothing with the
      # portal, and nothing without a display under GTK3.
      chosen = ENV.fetch("FERRO_OPTIONS", "")[/(?<=rfd:)[^,]+/]
      features = {
        nil => %w[xdg-portal wayland],
        "gtk3" => %w[gtk3],
        "gtk4" => %w[gtk4],
        "xdg-portal" => %w[xdg-portal],
        "common-controls-v6" => %w[xdg-portal wayland common-controls-v6],
      }.fetch(chosen)
      abort "built with \#{Ferro::Rfd::FEATURES}, not \#{features}" unless Ferro::Rfd::FEATURES == features
      # The extension loads only with rfd's shared library beside it
      # (gems/rfd/test/test_linking.rb), so the package carries it there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_rfd.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_rfd_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of rfd beside \#{extension}" unless dylib
      # An installed gem's build records its features beside the extension,
      # where a gem that uses rfd's library reads them; the fast check's
      # unpacked gem has had no build.
      if (installed = Gem.loaded_specs["ferro-rfd"])
        recorded = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-rfd", installed.full_gem_path).names
        abort "recorded \#{recorded}, not \#{features}" unless recorded == features
      end
      dialog = Ferro::Rfd::FileDialog.new.add_filter("Text", ["txt"]).set_title("Smoke")
      abort "rfd did not see the builder: \#{dialog.debug}" unless dialog.debug.include?('title: Some("Smoke")')
      if Ferro::Rfd.const_get(:PLATFORM) == :linux && features != %w[gtk4]
        bad = Ferro::Rfd::AsyncFileDialog.new
        features.include?("gtk3") ? bad.set_title("bad\\0title") : bad.add_filter("bad\\0name", ["txt"])
        begin
          bad.pick_file
          abort "a NUL byte reached rfd"
        rescue ArgumentError
        end
      end
      puts "ferro-rfd \#{Ferro::Rfd::VERSION} loads its extension, built with \#{features.join(", ")}"
    RUBY
  FerroGem.new(
    short_name: "global_hotkey",
    name: "ferro-global_hotkey",
    record_number: 25,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    crate: "ext/ferro_global_hotkey",
    extension: "lib/ferro/global_hotkey/ferro_global_hotkey",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::GlobalHotkey",
    platform_sigs: {},
    platform_probe: %(require "ferro/global_hotkey"; print Ferro::GlobalHotkey.const_get(:PLATFORM)),
    needs: %w[
      std
      rb_sys
      bytes
      magnus
      bitflags
      crossbeam_utils
      crossbeam_channel
      once_cell
      thiserror
      rustix
      x11rb
      objc2
      block2
      libc
      dispatch2
      objc2_core_foundation
      objc2_foundation
      objc2_core_graphics
      objc2_uniform_type_identifiers
      objc2_app_kit
    ],
    # The library holds the wrapped manager, and links
    # ferro_global_hotkey_core, whose symbols' names Cargo hashes with each
    # crate's path in a workspace, so a gem that uses the library holds both
    # crates at the paths they have here
    # (gems/global_hotkey/docs/contributors/design.md, "A gem that uses
    # ferro-global_hotkey").
    library_crates: {
      "ext/ferro_global_hotkey_dylib" => "ext/ferro_global_hotkey_dylib",
      "ext/ferro_global_hotkey_core" => "ext/ferro_global_hotkey_core",
    },
    test_hooks: true,
    smoke: <<~RUBY),
      require "ferro/global_hotkey"
      # The extension loads only with global-hotkey's shared library beside
      # it (gems/global_hotkey/test/test_linking.rb), so the package carries
      # the library there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_global_hotkey.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_global_hotkey_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of global-hotkey beside \#{extension}" unless dylib
      # Registering a hotkey takes it from every other program, so the
      # smoke test registers none. It parses a hotkey and writes it back
      # through global-hotkey, and reads the event channel without
      # waiting, which proves the extension loads and reaches the crate.
      hotkey = Ferro::GlobalHotkey::Hotkey::HotKey.from_str("shift+alt+KeyQ")
      abort "global-hotkey did not write the hotkey back: \#{hotkey}" unless hotkey.to_s == "shift+alt+KeyQ"
      begin
        Ferro::GlobalHotkey::GlobalHotKeyEvent.receiver.try_recv
        abort "an event arrived with no hotkey registered"
      rescue Ferro::GlobalHotkey::GlobalHotKeyEventReceiver::TryRecvError::Empty
      end
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::GlobalHotkey.const_get(:Native).const_defined?(:TEST_HOOKS)
      puts "ferro-global_hotkey \#{Ferro::GlobalHotkey::VERSION} loads its extension (\#{hotkey.class})"
    RUBY
  FerroGem.new(
    short_name: "idna",
    name: "ferro-idna",
    record_number: 26,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_idna",
    extension: "lib/ferro/idna/ferro_idna",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Idna",
    platform_sigs: {},
    platform_probe: %(require "ferro/idna"; print "any"),
    needs: %w[std rb_sys bytes magnus smallvec stable_deref_trait zerofrom yoke zerovec tinystr litemap writeable zerotrie icu_locale_core potential_utf utf8_iter icu_collections icu_provider icu_properties_data icu_properties],
    library_crates: { "ext/ferro_idna_dylib" => "ext/ferro_idna_dylib" },
    smoke: <<~RUBY),
      require "ferro/idna"
      # idna is pure computation over Unicode tables compiled into the
      # extension, so the smoke test runs it: UTS 46 to ASCII and back, and
      # a deny list idna would panic on, refused first.
      ascii = Ferro::Idna.domain_to_ascii_cow("B\u00FCcher.example", Ferro::Idna::AsciiDenyList::URL)
      abort "idna did not encode the domain: \#{ascii}" unless ascii == "xn--bcher-kva.example"
      abort "idna did not decode the domain" unless Ferro::Idna.domain_to_unicode(ascii) == ["b\u00FCcher.example", nil]
      begin
        Ferro::Idna::AsciiDenyList.new(false, "a")
        abort "a letter reached idna's deny list"
      rescue ArgumentError
      end
      puts "ferro-idna \#{Ferro::Idna::VERSION} loads its extension (\#{ascii})"
    RUBY
  FerroGem.new(
    short_name: "url",
    name: "ferro-url",
    record_number: 27,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_url",
    extension: "lib/ferro/url/ferro_url",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Url",
    platform_sigs: {},
    platform_probe: %(require "ferro/url"; print "any"),
    needs: %w[std rb_sys bytes magnus smallvec stable_deref_trait zerofrom yoke zerovec tinystr litemap writeable zerotrie icu_locale_core potential_utf utf8_iter icu_collections icu_provider icu_properties_data icu_properties percent_encoding form_urlencoded idna],
    # The library holds url's wrapped types and the UrlCell of ferro_url_core
    # that a wrapped Url holds, whose symbols' names Cargo hashes with each
    # crate's path in a workspace, so a gem that uses the library holds both
    # crates at the paths they have here
    # (gems/url/docs/contributors/design.md, "Wrapped types").
    library_crates: { "ext/ferro_url_dylib" => "ext/ferro_url_dylib", "ext/ferro_url_core" => "ext/ferro_url_core" },
    test_hooks: true,
    smoke: <<~RUBY),
      require "ferro/url"
      # The extension loads only with url's shared library beside it
      # (gems/url/test/test_linking.rb), so the package carries the library
      # there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_url.") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_url_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of url beside \#{extension}" unless dylib
      # url is pure computation, so the smoke test runs it: a parse, a
      # join, url's own error, and a slice the gem refuses before Rust's
      # slicing would panic.
      url = Ferro::Url::Url.parse("https://B\u00FCcher.example/a/b?q=1#top")
      abort "url did not parse the URL: \#{url}" unless url.host_str == "xn--bcher-kva.example"
      abort "url did not join" unless url.join("../c").as_str == "https://xn--bcher-kva.example/c"
      begin
        Ferro::Url::Url.parse("../main.css")
        abort "a relative URL parsed without a base"
      rescue Ferro::Url::ParseError::RelativeUrlWithoutBase
      end
      begin
        url[Ferro::Url::Position::AfterPath...Ferro::Url::Position::BeforePath]
        abort "a backward slice reached Rust"
      rescue RangeError
      end
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::Url.const_get(:Native).const_defined?(:TEST_HOOKS)
      puts "ferro-url \#{Ferro::Url::VERSION} loads its extension (\#{url})"
    RUBY
  FerroGem.new(
    short_name: "time",
    name: "ferro-time",
    record_number: 28,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_time",
    extension: "lib/ferro/time/ferro_time",
    packaged: %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Time",
    platform_sigs: {},
    platform_probe: %(require "ferro/time"; print "any"),
    # time's wider years, which change Display and RFC 2822
    # (gems/time/docs/contributors/design.md, "Large dates"). The
    # extension's [features] table forwards it to time and to the vendored
    # time-macros, so the macros read the wider years too.
    option_sets: { "large-dates" => %w[--features=large-dates] },
    option_platforms: { "large-dates" => FerroGem::PLATFORMS },
    unlinted_sets: %w[large-dates],
    needs: %w[std rb_sys bytes magnus unicode_ident proc_macro2 libc],
    # A gem that uses time's library holds it, ferro_time_core, which its
    # wrapped types use, and the patched time-macros at the paths they have
    # here (gems/time/docs/contributors/design.md, "A gem that uses
    # ferro-time").
    library_crates: {
      "ext/ferro_time_core" => "ext/ferro_time_core",
      "ext/ferro_time_dylib" => "ext/ferro_time_dylib",
      "vendor/time_macros_time" => "vendor/time_macros_time",
    },
    smoke: <<~RUBY),
      require "ferro/time"
      # time is pure computation over its own types, so the smoke test runs
      # it: the features it was built with (FERRO_OPTIONS names the option
      # set the check installed) and the last year they allow, a parse with
      # time's ISO 8601 parser, a format with a version 3 description,
      # time's own parse error, and an overflow refused before time would
      # panic.
      t = Ferro::Time
      chosen = ENV.fetch("FERRO_OPTIONS", "")[/(?<=time:)[^,]+/]
      features = { nil => [], "large-dates" => %w[large-dates] }.fetch(chosen)
      abort "built with \#{t::FEATURES}, not \#{features}" unless t::FEATURES == features
      # An installed gem's build records its features beside the extension,
      # where a gem that uses time's library reads them; the fast check's
      # unpacked gem has had no build.
      if (installed = Gem.loaded_specs["ferro-time"])
        recorded = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-time", installed.full_gem_path).names
        abort "recorded \#{recorded}, not \#{features}" unless recorded == features
      end
      last = features.empty? ? 9999 : 999_999
      abort "years end at \#{t::Date::MAX.year}, not \#{last}" unless t::Date::MAX.year == last
      at = t::OffsetDateTime.parse("2026-10-26T12:00:00.000Z", t::FormatDescription::WellKnown::Iso8601::DEFAULT)
      abort "time did not parse the date: \#{at}" unless at.unix_timestamp == 1_793_016_000
      day = t::FormatDescription.parse_owned(3, "[year]-[month]-[day]")
      abort "time did not format the date" unless at.format(day) == "2026-10-26"
      begin
        t::OffsetDateTime.parse("2026-13-01T00:00:00Z", t::FormatDescription::WellKnown::Iso8601::DEFAULT)
        abort "a thirteenth month parsed"
      rescue t::Error::Parse
      end
      begin
        t::Date::MAX + t::Duration::DAY
        abort "an overflow reached time"
      rescue RangeError
      end
      puts "ferro-time \#{t::VERSION} loads its extension (\#{at})"
    RUBY
  FerroGem.new(
    short_name: "notify_rust",
    name: "ferro-notify_rust",
    record_number: 24,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    crate: "ext/ferro_notify_rust",
    extension: "lib/ferro/notify_rust/ferro_notify_rust",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::NotifyRust",
    needs: %w[
      std
      rb_sys
      bytes
      magnus
      log
      bitflags
      cfg_if
      num_traits
      crossbeam_utils
      either
      smallvec
      image
      thiserror
      unicode_ident
      proc_macro2
      serde_core
      serde
      winnow
      libc
      time
      futures_core
      futures_io
      parking
      pin_project_lite
      rustix
      objc2
      block2
      dispatch2
      core_foundation_sys
      objc2_core_foundation
      objc2_foundation
      windows_link
      windows_core
      windows
      windows_version
    ],
    # The library holds the wrapped notification and handle, and links
    # ferro_notify_rust_core, whose symbols' names Cargo hashes with each
    # crate's path in a workspace, so a gem that uses the library holds both
    # crates at the paths they have here
    # (gems/notify_rust/docs/contributors/design.md, "A gem that uses
    # ferro-notify_rust").
    library_crates: {
      "ext/ferro_notify_rust_core" => "ext/ferro_notify_rust_core",
      "ext/ferro_notify_rust_dylib" => "ext/ferro_notify_rust_dylib",
    },
    # A build with preview-macos-un has another macOS API, so its
    # signatures are a platform of their own, "macos-un". So are a Linux
    # build's with dbus-rs, "linux-d", and with dbus-rs and without zbus,
    # "linux-d-only", which has no async API and no Error::Zbus.
    platform_sigs: {
      "linux" => %w[
        sig/ferro/notify_rust/linux.rbs
        sig/ferro/notify_rust/internal_linux.rbs
        sig/ferro/notify_rust/native_linux.rbs
        sig/ferro/notify_rust/deref.rbs
        sig/ferro/notify_rust/linux_un.rbs
        sig/ferro/notify_rust/async.rbs
        sig/ferro/notify_rust/internal_async.rbs
        sig/ferro/notify_rust/zbus.rbs
    ],
      "linux-d" => %w[
        sig/ferro/notify_rust/linux.rbs
        sig/ferro/notify_rust/internal_linux.rbs
        sig/ferro/notify_rust/native_linux.rbs
        sig/ferro/notify_rust/deref.rbs
        sig/ferro/notify_rust/linux_un.rbs
        sig/ferro/notify_rust/async.rbs
        sig/ferro/notify_rust/internal_async.rbs
        sig/ferro/notify_rust/zbus.rbs
        sig/ferro/notify_rust/dbus.rbs
    ],
      "linux-d-only" => %w[
        sig/ferro/notify_rust/linux.rbs
        sig/ferro/notify_rust/internal_linux.rbs
        sig/ferro/notify_rust/native_linux.rbs
        sig/ferro/notify_rust/deref.rbs
        sig/ferro/notify_rust/linux_un.rbs
        sig/ferro/notify_rust/dbus.rbs
    ],
      "macos" => %w[sig/ferro/notify_rust/apple.rbs sig/ferro/notify_rust/native_apple.rbs sig/ferro/notify_rust/apple_ns.rbs sig/ferro/notify_rust/native_apple_ns.rbs],
      "macos-un" => %w[
        sig/ferro/notify_rust/apple.rbs
        sig/ferro/notify_rust/native_apple.rbs
        sig/ferro/notify_rust/user_notifications.rbs
        sig/ferro/notify_rust/native_user_notifications.rbs
        sig/ferro/notify_rust/internal_user_notifications.rbs
        sig/ferro/notify_rust/deref.rbs
        sig/ferro/notify_rust/linux_un.rbs
        sig/ferro/notify_rust/async.rbs
        sig/ferro/notify_rust/internal_async.rbs
    ],
      "windows" => %w[sig/ferro/notify_rust/windows.rbs sig/ferro/notify_rust/deref.rbs],
    },
    platform_probe: <<~RUBY,
      require "ferro/notify_rust"
      platform = Ferro::NotifyRust.const_get(:PLATFORM).to_s
      features = Ferro::NotifyRust::FEATURES
      platform += "-un" if platform == "macos" && features.include?("preview-macos-un")
      platform += "-d" if platform == "linux" && features.intersect?(%w[d d_vendored])
      platform += "-only" if platform == "linux-d" && !features.include?("z")
      print(platform)
    RUBY
    test_hooks: true,
    # notify-rust's UNUserNotificationCenter backend for macOS
    # (gems/notify_rust/docs/contributors/design.md, "Cargo features and
    # dependencies").
    option_sets: {
      "preview-macos-un" => %w[--features=preview-macos-un],
      # notify-rust's dbus-rs transport beside zbus.
      "d" => %w[--features=d],
      "d_vendored" => %w[--features=d_vendored],
      # dbus-rs alone, without notify-rust's default zbus, as its README
      # builds it (README.md:67-69). A bare --no-default-features is no set:
      # notify-rust refuses it on Linux (src/xdg/mod.rs:394-399).
      "d-only" => %w[--no-default-features --features=d],
      "d_vendored-only" => %w[--no-default-features --features=d_vendored],
    },
    option_platforms: {
      "preview-macos-un" => %w[macos],
      "d" => %w[linux],
      "d_vendored" => %w[linux],
      "d-only" => %w[linux],
      # Every cfg that names d_vendored, in notify-rust and in the gem, takes
      # d in its place, so this build compiles the Rust that d-only's does and
      # links the libdbus that d_vendored's does.
      "d_vendored-only" => [],
    },
    option_sig_platforms: {
      "preview-macos-un" => "macos-un",
      "d" => "linux-d",
      "d_vendored" => "linux-d",
      "d-only" => "linux-d-only",
      "d_vendored-only" => "linux-d-only",
    },
    smoke: <<~RUBY),
      require "ferro/notify_rust"
      # Showing a notification needs a desktop, so the smoke test shows
      # none. It checks the features it was built with (FERRO_OPTIONS
      # names the option set the check installed), builds a notification
      # through notify-rust and reads a field back, and converts a value
      # through notify-rust's own rules, which proves the extension loads
      # and reaches the crate.
      chosen = ENV.fetch("FERRO_OPTIONS", "")[/(?<=notify_rust:)[^,]+/]
      features = {
        nil => %w[z],
        "preview-macos-un" => %w[z preview-macos-un],
        "d" => %w[z d],
        "d_vendored" => %w[z d_vendored],
        "d-only" => %w[d],
        "d_vendored-only" => %w[d_vendored],
      }.fetch(chosen)
      abort "built with \#{Ferro::NotifyRust::FEATURES}, not \#{features}" unless Ferro::NotifyRust::FEATURES == features
      # The extension loads only with notify-rust's shared library beside it
      # (gems/notify_rust/test/test_linking.rb), so the package carries it there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_notify_rust.") && !path.end_with?(".rb") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_notify_rust_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of notify-rust beside \#{extension}" unless dylib
      # An installed gem's build records its features beside the extension,
      # where a gem that uses notify-rust's library reads them; the fast
      # check's unpacked gem has had no build.
      if (installed = Gem.loaded_specs["ferro-notify_rust"])
        recorded = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-notify_rust", installed.full_gem_path).names
        abort "recorded \#{recorded}, not \#{features}" unless recorded == features
      end
      notification = Ferro::NotifyRust::Notification.new.summary("Smoke").action("ok", "OK")
      abort "notify-rust did not see the summary: \#{notification.inspect}" unless notification.summary == "Smoke"
      abort "notify-rust did not parse an urgency" unless Ferro::NotifyRust::Urgency.from_str("High") == Ferro::NotifyRust::Urgency::Critical
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::NotifyRust.const_get(:Native).const_defined?(:TEST_HOOKS)
      puts "ferro-notify_rust \#{Ferro::NotifyRust::VERSION} loads its extension (\#{notification.class})"
    RUBY
  FerroGem.new(
    short_name: "usage_lib",
    name: "ferro-usage_lib",
    record_number: 29,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_usage_lib",
    extension: "lib/ferro/usage_lib/ferro_usage_lib",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::UsageLib",
    platform_sigs: {},
    platform_probe: %(require "ferro/usage_lib"; print "any"),
    needs: %w[std rb_sys bytes magnus libc memchr regex bitflags either cfg_if log num_traits serde_core thiserror serde winnow unicode_width miette],
    # A gem that uses usage-lib's library holds it, and ferro_usage_lib_core,
    # which its native objects use, at the paths they have here
    # (gems/usage_lib/docs/contributors/design.md, "A gem that uses
    # ferro-usage_lib").
    library_crates: {
      "ext/ferro_usage_lib_core" => "ext/ferro_usage_lib_core",
      "ext/ferro_usage_lib_dylib" => "ext/ferro_usage_lib_dylib",
    },
    test_hooks: true,
    # usage-lib's features that change what a parse accepts, and its
    # default renderers left out, all of them, or all but cli-help, the
    # Markdown renderer, or the man page renderer, since the two renderers
    # each need cli-help
    # (gems/usage_lib/docs/contributors/design.md, "Cargo features").
    option_sets: {
      "validation" => %w[--features=validation],
      "unstable_choices_env" => %w[--features=unstable_choices_env],
      "no-default-features" => %w[--no-default-features],
      "cli-help" => %w[--no-default-features --features=cli-help],
      "markdown" => %w[--no-default-features --features=markdown],
      "manpage" => %w[--no-default-features --features=manpage],
    },
    # validation alone brings crates the default build lacks, such as psm,
    # which has assembly for each system.
    option_platforms: {
      "validation" => FerroGem::PLATFORMS,
      **%w[unstable_choices_env no-default-features cli-help markdown manpage].to_h { |set| [set, %w[linux]] },
    },
    unlinted_sets: %w[cli-help markdown manpage],
    # The unstable_choices_env build also defines SpecChoices#env=,
    # #set_env, SpecChoices.env, and SpecArgBuilder#choices_env. A build
    # without usage-lib's defaults has no renderers, and one with cli-help
    # alone has Docs::Cli and UsageErr::TeraError but neither the Markdown
    # nor the man page one. A build with markdown or manpage alone has
    # cli-help's too, and its own renderer, but not the other.
    feature_sigs: {
      "unstable_choices_env" => {
        with: "sig/ferro/usage_lib/spec/choices_with_env.rbs",
      },
      "no-default-features" => {
        without: %w[
          sig/ferro/usage_lib/docs.rbs
          sig/ferro/usage_lib/internal_cli_help.rbs
          sig/ferro/usage_lib/native_cli_help.rbs
          sig/ferro/usage_lib/tera_error.rbs
          sig/ferro/usage_lib/docs/markdown.rbs
          sig/ferro/usage_lib/native_markdown.rbs
          sig/ferro/usage_lib/docs/manpage.rbs
          sig/ferro/usage_lib/native_manpage.rbs
        ],
      },
      "cli-help" => {
        without: %w[
          sig/ferro/usage_lib/docs/markdown.rbs
          sig/ferro/usage_lib/native_markdown.rbs
          sig/ferro/usage_lib/docs/manpage.rbs
          sig/ferro/usage_lib/native_manpage.rbs
        ],
      },
      "markdown" => {
        without: %w[
          sig/ferro/usage_lib/docs/manpage.rbs
          sig/ferro/usage_lib/native_manpage.rbs
        ],
      },
      "manpage" => {
        without: %w[
          sig/ferro/usage_lib/docs/markdown.rbs
          sig/ferro/usage_lib/native_markdown.rbs
        ],
      },
    },
    smoke: <<~RUBY),
      require "ferro/usage_lib"
      # usage is pure computation over a spec unless the spec runs a
      # command, so the smoke test checks the features it was built with
      # (FERRO_OPTIONS names the option set the check installed), reads a
      # spec, writes it back as KDL, and raises usage's own error for text
      # that is not KDL.
      set = ENV.fetch("FERRO_OPTIONS", "")[/(?<=usage_lib:)[^,]+/]
      chosen = {
        nil => %w[docs markdown manpage roff cli-help],
        "validation" => %w[docs markdown manpage roff cli-help validation],
        "unstable_choices_env" => %w[docs markdown manpage roff cli-help unstable_choices_env],
        "no-default-features" => [],
        "cli-help" => %w[cli-help],
        "markdown" => %w[markdown cli-help],
        "manpage" => %w[manpage cli-help],
      }.fetch(set)
      abort "built with \#{Ferro::UsageLib::FEATURES}, not \#{chosen}" unless Ferro::UsageLib::FEATURES == chosen
      # An installed gem's build records its features beside the extension,
      # where a gem that uses usage-lib's library reads them; the fast check's
      # unpacked gem has had no build.
      if (installed = Gem.loaded_specs["ferro-usage_lib"])
        recorded = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-usage_lib", installed.full_gem_path).names
        abort "recorded \#{recorded}, not \#{chosen}" unless recorded == chosen
      end
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::UsageLib.const_get(:Native).const_defined?(:TEST_HOOKS)
      spec = Ferro::UsageLib::Spec.from_str(%(bin "smoke"\nflag "-v --verbose"))
      abort "usage did not read the spec: \#{spec}" unless spec.to_s.include?(%(flag "-v --verbose"))
      begin
        Ferro::UsageLib::Spec.from_str("flag {")
        abort "text that is not KDL read as a spec"
      rescue Ferro::UsageLib::Error::UsageErr::KdlError
      end
      puts "ferro-usage_lib \#{Ferro::UsageLib::VERSION} loads its extension"
    RUBY
  FerroGem.new(
    short_name: "kdl",
    name: "ferro-kdl",
    record_number: 30,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_kdl",
    extension: "lib/ferro/kdl/ferro_kdl",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES NOTICE NOTICE.license],
    native_namespace: "Ferro::Kdl",
    platform_sigs: {},
    platform_probe: %(require "ferro/kdl"; print "any"),
    needs: %w[std rb_sys bytes magnus memchr cfg_if once_cell num_traits serde_core serde unicode_width miette],
    # A gem that uses kdl's library holds it, and ferro_kdl_core, which its
    # native objects use, at the paths they have here
    # (gems/kdl/docs/contributors/design.md, "A gem that uses ferro-kdl").
    library_crates: { "ext/ferro_kdl_core" => "ext/ferro_kdl_core", "ext/ferro_kdl_dylib" => "ext/ferro_kdl_dylib" },
    test_hooks: true,
    # kdl's v1, which reads KDL version 1.0.0 through kdl 4.7.1, and its
    # v1-fallback, which makes every parse fall back to it and implies v1
    # (gems/kdl/docs/contributors/design.md, "Cargo features"). v1 brings
    # kdl 4.7.1 and two more shared libraries, which each system's linker and
    # loader meet, and v1-fallback brings none beyond v1's.
    option_sets: { "v1" => %w[--features=v1], "v1-fallback" => %w[--features=v1-fallback] },
    option_platforms: { "v1" => FerroGem::PLATFORMS, "v1-fallback" => %w[linux] },
    # parse_v1 on the four types that parse, v1_to_v2, v2_to_v1, and ensure_v1
    # exist only in a build with v1, which v1-fallback builds too.
    feature_sigs: {
      "v1" => { with: %w[sig/ferro/kdl/v1.rbs sig/ferro/kdl/native_v1.rbs sig/ferro/kdl/internal_v1.rbs] },
      "v1-fallback" => { with: %w[sig/ferro/kdl/v1.rbs sig/ferro/kdl/native_v1.rbs sig/ferro/kdl/internal_v1.rbs] },
    },
    smoke: <<~RUBY),
      require "ferro/kdl"
      # kdl is pure computation, so the smoke test runs it: the features
      # the build has (FERRO_OPTIONS names the option set the check
      # installed), a parse and its text back, byte for byte, and kdl's own
      # error with the span of what it refused.
      set = ENV.fetch("FERRO_OPTIONS", "")[/(?<=kdl:)[^,]+/]
      features = { nil => [], "v1" => %w[v1], "v1-fallback" => %w[v1 v1-fallback] }.fetch(set)
      abort "built with \#{Ferro::Kdl::FEATURES}, not \#{features}" unless Ferro::Kdl::FEATURES == features
      # An installed gem's build records its features beside the extension,
      # where a gem that uses kdl's library reads them; the fast check's
      # unpacked gem has had no build.
      if (installed = Gem.loaded_specs["ferro-kdl"])
        recorded = Ferro::Std.const_get(:LibraryFeatures).installed("ferro-kdl", installed.full_gem_path).names
        abort "recorded \#{recorded}, not \#{features}" unless recorded == features
      end
      # The package is built without the hooks the repository's tests
      # read; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::Kdl.const_get(:Native).const_defined?(:TEST_HOOKS)
      if features.include?("v1")
        v1 = Ferro::Kdl::KdlDocument.parse_v1("node true null")
        abort "kdl did not read KDL 1" unless v1.get("node")[0] == Ferro::Kdl::KdlValue::Bool.new(true)
        abort "kdl did not convert KDL 1" unless Ferro::Kdl::KdlDocument.v1_to_v2("node true\n") == "node #true\n"
      end
      if features.include?("v1-fallback")
        fallback = Ferro::Kdl::KdlDocument.parse("node true")
        abort "kdl did not fall back to KDL 1" unless fallback.get("node")[0] == Ferro::Kdl::KdlValue::Bool.new(true)
      end
      text = %(// a comment\nnode 1 "two" key=#true {\n    child\n}\n)
      document = Ferro::Kdl::KdlDocument.parse(text)
      abort "kdl did not print the document back: \#{document}" unless document.to_s == text
      begin
        Ferro::Kdl::KdlDocument.parse("node 1.")
        abort "kdl parsed a number it refuses"
      rescue Ferro::Kdl::KdlError => error
        abort "kdl gave no diagnostic" if error.diagnostics.empty?
      end
      puts "ferro-kdl \#{Ferro::Kdl::VERSION} loads its extension"
    RUBY
  FerroGem.new(
    short_name: "dirs",
    name: "ferro-dirs",
    record_number: 31,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_dirs",
    extension: "lib/ferro/dirs/ferro_dirs",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Dirs",
    platform_sigs: {},
    platform_probe: %(require "ferro/dirs"; print "any"),
    needs: %w[std rb_sys bytes magnus libc],
    test_hooks: true,
    smoke: <<~RUBY),
      require "ferro/dirs"
      # dirs reads the user's environment and the system's records of
      # the user's folders, so the smoke test asks it for each folder,
      # whose answer is a String or nil wherever the check runs, and for
      # the home folder, which every machine that runs the check has.
      names = %i[home_dir cache_dir config_dir config_local_dir data_dir data_local_dir executable_dir
        preference_dir runtime_dir state_dir audio_dir desktop_dir document_dir download_dir font_dir
        picture_dir public_dir template_dir video_dir]
      names.each do |name|
        answer = Ferro::Dirs.public_send(name)
        abort "\#{name} answered \#{answer.inspect}" unless answer.nil? || answer.is_a?(String)
      end
      home = Ferro::Dirs.home_dir
      abort "dirs found no home folder" if home.nil? || home.empty?
      # The package is built without the hooks the repository's tests
      # call; a build with them defines Native::TEST_HOOKS.
      abort "the package has test hooks" if Ferro::Dirs.const_get(:Native).const_defined?(:TEST_HOOKS)
      puts "ferro-dirs \#{Ferro::Dirs::VERSION} loads its extension (\#{home})"
    RUBY
  FerroGem.new(
    short_name: "urlpattern",
    name: "ferro-urlpattern",
    record_number: 32,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    display: false,
    crate: "ext/ferro_urlpattern",
    extension: "lib/ferro/urlpattern/ferro_urlpattern",
    packaged: %w[lib sig ext vendor Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES LICENSE-MIT],
    native_namespace: "Ferro::Urlpattern",
    platform_sigs: {},
    needs: %w[std rb_sys bytes magnus serde_core serde smallvec stable_deref_trait zerofrom yoke zerovec tinystr litemap writeable zerotrie icu_locale_core potential_utf utf8_iter icu_collections icu_provider icu_properties_data icu_properties percent_encoding form_urlencoded idna memchr regex url],
    library_crates: { "ext/ferro_urlpattern_dylib" => "ext/ferro_urlpattern_dylib" },
    platform_probe: %(require "ferro/urlpattern"; print "any"),
    smoke: <<~RUBY),
      require "ferro/urlpattern"
      pattern = Ferro::Urlpattern::UrlPattern.parse(
        Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/users/:id"),
        Ferro::Urlpattern::UrlPatternOptions.default
      )
      input = Ferro::Urlpattern::UrlPatternMatchInput::Init.new(
        Ferro::Urlpattern::UrlPatternInit.default.with(pathname: "/users/123")
      )
      id = pattern.exec(input)&.pathname&.groups&.fetch("id")
      abort "urlpattern matched \#{id.inspect}" unless id == "123"
      puts "ferro-urlpattern \#{Ferro::Urlpattern::VERSION} loads its extension"
    RUBY
  FerroGem.new(
    short_name: "tao",
    name: "ferro-tao",
    record_number: 33,
    precompiled: FerroGem::PRECOMPILED_PLATFORMS,
    system_libraries: true,
    crate: "ext/ferro_tao",
    extension: "lib/ferro/tao/ferro_tao",
    packaged: %w[lib sig ext Cargo.toml Cargo.lock Cargo.lock.license README.rdoc CHANGELOG.md LICENSES],
    native_namespace: "Ferro::Tao",
    platform_sigs: {},
    platform_probe: %(require "ferro/tao"; print Ferro::Tao.const_get(:Native)::PLATFORM),
    needs: %w[std rb_sys bytes magnus percent_encoding form_urlencoded stable_deref_trait writeable zerofrom libc smallvec bitflags cfg_if log once_cell crossbeam_utils crossbeam_channel pin_project_lite futures_core windows_link windows_core futures_io parking windows_version windows parking_lot litemap yoke utf8_iter icu_properties_data zerovec zerotrie tinystr potential_utf memchr icu_locale_core icu_collections icu_provider icu_properties objc2 block2 dispatch2 objc2_core_foundation objc2_foundation objc2_core_graphics objc2_uniform_type_identifiers objc2_app_kit core_foundation_sys raw_window_handle dpi idna url],
    # The library holds the wrapped event loop, and links ferro_tao_core, whose
    # symbols' names Cargo hashes with each crate's path in a workspace, so a
    # gem that uses the library holds both crates at the paths they have here
    # (gems/tao/docs/contributors/design.md, "A gem that uses ferro-tao").
    library_crates: {
      "ext/ferro_tao_core" => "ext/ferro_tao_core",
      "ext/ferro_tao_dylib" => "ext/ferro_tao_dylib",
    },
    smoke: <<~RUBY),
      require "ferro/tao"
      # The extension loads and names the platform tao was compiled for.
      platform = Ferro::Tao.const_get(:Native)::PLATFORM
      abort "the extension names no platform: \#{platform.inspect}" unless %i[linux macos windows].include?(platform)
      # The extension loads only with tao's shared library beside it
      # (gems/tao/test/test_linking.rb), so the package carries it there.
      extension = $LOADED_FEATURES.find { |path| File.basename(path).start_with?("ferro_tao.") && !path.end_with?(".rb") }
      abort "the extension did not load" unless extension
      dylib = Dir.children(File.dirname(extension)).find { |name| name.match?(/\\A(?:lib)?ferro_tao_dylib\\.(?:so|dylib|dll)\\z/) }
      abort "no shared library of tao beside \#{extension}" unless dylib
      puts "ferro-tao \#{Ferro::Tao::VERSION} loads its extension (\#{platform})"
    RUBY
].freeze
FerroGem.check_precompiled(FERRO_GEMS)
