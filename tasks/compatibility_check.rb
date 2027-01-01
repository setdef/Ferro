# frozen_string_literal: true

require "fileutils"
require "open3"
require "rubygems/package"
require "tmpdir"
require_relative "compatible_releases"
require_relative "desktop"
require_relative "ferro_gems"
require_relative "library_interface"
require_relative "platform_gem"
require_relative "release_mix"
require_relative "released_gems"
require_relative "unreleased_changes"

# Checks, for a precompiled gem that the next release would publish, that it
# runs with the releases people have
# (docs/contributors/design/repository.md, "The version of a gem that only
# holds a library"), on the platform and with each of the Rubies that the
# gem was built for:
#
# - Where its last release only holds a library, extensions built on that
#   release run with the gem, or the gem's version or CHANGELOG says that it
#   is a breaking release.
# - The gem loads with the oldest releases that it requires.
# - Where the gem has Ruby that other gems call, and that changed, the last
#   release of each gem that accepts this one loads with it, and configures
#   its build with it.
#
# A gem that the next release leaves out, since its CHANGELOG lists nothing,
# is checked as well, and what is found is printed: its next release fails
# for it.
class CompatibilityCheck
  # Raised when the gem doesn't run with a release it has to; the message
  # says which gem and why.
  class Failure < StandardError; end

  # The Ruby that the other gems load from a gem: what its build code holds
  # but for extconf.rb, and the constants that its lib/ keeps private.
  SHARED_RUBY = %w[ext/**/*.rb lib/**/internal/**/*.rb].freeze

  # [root] The repository.
  # [released] The releases people have (ReleasedGems).
  # [rubies] The Rubies to load the gems with (PlatformGem::Ruby), of which
  #   the one running this is the first to configure a build with.
  # [folder] The folder with the precompiled gems built from the repository.
  def initialize(root:, released:, rubies:, folder:, platform:, out: $stdout)
    @root = root
    @released = released
    @rubies = rubies
    @folder = folder
    @platform = platform
    @out = out
    @people_have = {}
    @in_repository = {}
  end

  # Checks +gem+ (FerroGem), whose precompiled gem is +file+.
  def check(gem, file)
    built = release(file)
    before = @released.newest(gem.name, built.version)
    return @out.puts("✅ #{built}: no release of it yet for anything to run with") unless before

    Dir.mktmpdir("ferro-compatible") do |work|
      old = unpack(@released.file(gem.name, before), work)
      new = unpack(file, work)
      check_library(gem, [before, old], [built, new])
      check_oldest(gem, built, work)
      check_dependents(gem, built, old, new, work)
    end
  rescue LibraryInterface::Failure, ReleaseMix::Failure, ReleasedGems::Failure => e
    raise Failure, "#{gem.name}: #{e.message}"
  end

  # Fails where extensions built on the last release, a library's, don't run
  # with the gem, and nothing says that it is a breaking release.
  private def check_library(gem, before, now)
    (version, old), (built, new) = before, now
    return if FerroGem.ruby_api?(old)

    found = reasons(gem, old, new, built, version)
    return @out.puts("✅ #{built}: what was built on #{version} runs with it") if found.empty?
    return @out.puts("✅ #{built} says that it breaks what was built on #{version}") if breaking?(gem, version, built)

    told = "#{gem.name}: an extension built on #{version} may not run with this build:\n" +
      found.map { |reason| "  #{reason}" }.join("\n") +
      "\nMark the entry for it in #{gem.dir}/CHANGELOG.md with **Breaking:**."
    raise Failure, told if next_release?(gem, built)

    @out.puts "⚠️ #{told}\nNo release of it is due, so this fails nothing yet."
  end

  # Why extensions built on the release in +old+ might not run with the one
  # in +new+.
  private def reasons(gem, old, new, built, version)
    return ["the gem has a Ruby API, which its version is about from now on"] if FerroGem.ruby_api?(new)

    crates = gem.library_crates.keys
    LibraryInterface.new(old, crates).differences(LibraryInterface.new(new, crates)) +
      moved_needs(release(@released.file(gem.name, version)), built)
  end

  # The libraries below the gem's that the two releases require from
  # different sides of a breaking release, so that what runs with one
  # release's libraries can't run with the other's.
  private def moved_needs(before, built)
    lowest = -> (release) { release.needs.to_h { |need| [need.name, need.requirement.requirements.first.last] } }
    was = lowest.call(before)
    lowest.call(built).filter_map do |name, version|
      next unless was[name] && CompatibleReleases.broken?(was[name], version)

      "it requires #{name} #{version}, a breaking release after the #{was[name]} that #{before.version} requires"
    end
  end

  private def breaking?(gem, before, built)
    CompatibleReleases.broken?(before, built.version) || changes(gem).breaking?
  end

  # Whether the next release publishes this build of +gem+: in a run that
  # releases it, its version has no release yet, and in another run, its
  # CHANGELOG lists what is waiting.
  private def next_release?(gem, built)
    !@released.versions(gem.name).include?(built.version) || changes(gem).any?
  end

  private def changes(gem)
    UnreleasedChanges.new(File.read(File.join(@root, gem.dir, "CHANGELOG.md"), encoding: "UTF-8"))
  end

  # Fails where the gem doesn't load with the oldest releases that it
  # requires. Where those are the ones in the repository, package:deliver has
  # loaded it with them.
  private def check_oldest(gem, built, work)
    return unless next_release?(gem, built)

    mix = ReleaseMix.new { |name| oldest_first(name) }.of([built])
    return if mix.all? { |each| each.version == in_repository(each.name)&.version }

    run_together(gem, mix, File.join(work, "oldest"))
    @out.puts "✅ #{built} loads with the oldest releases it requires: #{(mix - [built]).join(', ')}"
  end

  # Fails where the last release of a gem that accepts this one doesn't load
  # or configure with it. Only a change to SHARED_RUBY can do that:
  # check_library has compared the rest.
  private def check_dependents(gem, built, old, new, work)
    return if shared_ruby(old) == shared_ruby(new) || breaking?(gem, @released.newest(gem.name, built.version), built)

    dependents = FERRO_GEMS.select { |each| each.needs.include?(gem.short_name) }.filter_map do |dependent|
      last = released(dependent.name).last
      mix = mix_with(built, last) if last && last.needs.any? { |need| need.name == gem.name && need.requirement.satisfied_by?(built.version) }
      [dependent, last, mix] if mix
    end
    return if dependents.empty?

    dependents.each do |dependent, last, mix|
      run_together(dependent, mix, File.join(work, "dependents"))
    rescue Failure => e
      raise Failure, "#{built} breaks #{last}, and has to be a breaking release, marked with **Breaking:** in " \
        "#{gem.dir}/CHANGELOG.md, or keep what #{dependent.name} calls:\n#{e.message}"
    end
    @out.puts "✅ #{built} runs with the last releases of the #{dependents.size} gems that accept it"
  end

  # The releases that RubyGems would activate for +built+ and +last+, the last
  # release of a gem that accepts it, or +nil+ where none fit both, so that it
  # never activates the two together.
  private def mix_with(built, last)
    ReleaseMix.new { |name| released(name).last(1) + [in_repository(name)].compact }.of([built, last])
  rescue ReleaseMix::Failure
    nil
  end

  # The text of each file of SHARED_RUBY in the gem unpacked in +dir+.
  private def shared_ruby(dir)
    files = SHARED_RUBY.flat_map { |pattern| Dir.glob(pattern, base: dir) }
    files.reject { |path| File.basename(path) == "extconf.rb" }.sort.to_h { |path| [path, File.read(File.join(dir, path), encoding: "UTF-8")] }
  end

  # Installs the releases of +mix+ for each Ruby below +home+, and with each
  # loads +gem+ among them. Then has the Ruby running this configure the
  # gem's build with them, as an install from source does first.
  private def run_together(gem, mix, home)
    ordered = FERRO_GEMS.filter_map { |each| mix.find { |release| release.name == each.name } }
    @rubies.each do |ruby|
      env = install(ordered, File.join(home, ruby.abi), ruby)
      activated = ordered.map { |release| "gem #{release.name.inspect}, #{"= #{release.version}".inspect}\n" }.join
      run(gem, ordered, env, ruby.executable, "-e", "#{activated}require #{gem.name.sub('-', '/').inspect}", chdir: home)
    end
    configure(gem, ordered, home)
  end

  private def configure(gem, ordered, home)
    return unless gem.built_on?

    host = @rubies.find { |ruby| ruby.executable == RbConfig.ruby }
    built = ordered.find { |release| release.name == gem.name }
    extconf = File.join(home, host.abi, "gems", "#{built.name}-#{built.version}-#{@platform}", gem.crate, "extconf.rb")
    Dir.mktmpdir("configure", home) do |build|
      run(gem, ordered, environment(File.join(home, host.abi)), host.executable, *PlatformGem.rb_sys_load_path, extconf, chdir: build)
    end
  end

  # Installs +releases+ into +home+ with +ruby+, but for those that are there
  # already, and answers the environment in which Ruby finds them there.
  private def install(releases, home, ruby)
    env = environment(home)
    missing = releases.reject { |release| File.directory?(File.join(home, "gems", "#{release.name}-#{release.version}-#{@platform}")) }
    return env if missing.empty?

    FileUtils.mkdir_p(home)
    capture(env, ruby.executable, "-S", "gem", "install", "--local", "--no-document", "--ignore-dependencies", "--install-dir", home,
      *missing.map { |release| File.expand_path(release.file) }, chdir: home) { |output| raise Failure, output }
    env
  end

  private def environment(home)
    PlatformGem::UNBUNDLED.merge(Desktop::NO_BUS, "GEM_HOME" => home)
  end

  private def run(gem, releases, env, *command, chdir:)
    capture(env, *command, chdir:) do |output|
      raise Failure, "#{gem.name} doesn't run with #{releases.reject { |release| release.name == gem.name }.join(', ')}:\n#{output}"
    end
  end

  # Runs +command+, and yields what it printed where it fails.
  private def capture(env, *command, chdir:)
    output, status = Open3.capture2e(env, *command, chdir:)
    yield "#{command.join(' ')}\n#{output}" unless status.success?
  end

  # The releases of the gem named +name+ that people have, from the oldest.
  private def released(name)
    @people_have[name] ||= @released.versions(name).map do |version|
      ReleaseMix::Release.new(name, version) { @released.file(name, version) }
    end
  end

  # The releases of the gem named +name+ that people will have once what waits
  # is released, from the oldest. A gem whose changes wait for a release has the
  # version of its last one until Cutter raises it, so its build in the
  # repository stands in that release's place.
  private def oldest_first(name)
    built = in_repository(name) or return released(name)
    waits = next_release?(FERRO_GEMS.find { |gem| gem.name == name }, built)
    (waits ? released(name).reject { |release| release.version == built.version } : released(name)) + [built]
  end

  # The gem named +name+ as the repository builds it, where that is no
  # release yet, or is what package:deliver loaded.
  private def in_repository(name)
    @in_repository.fetch(name) do
      file = Dir.glob(File.join(@folder, "#{name}-[0-9]*-#{@platform}.gem")).max_by { |path| File.mtime(path) }
      @in_repository[name] = (release(file) if file)
    end
  end

  private def release(file)
    spec = Gem::Package.new(file).spec
    ReleaseMix::Release.new(spec.name, spec.version) { file }
  end

  private def unpack(file, work)
    File.join(work, "unpacked-#{Dir.children(work).size}").tap { |dir| Gem::Package.new(file).extract_files(dir) }
  end
end
