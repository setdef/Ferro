# frozen_string_literal: true

require "digest"
require "tmpdir"
require_relative "compatibility_check"
require_relative "package_check"
require_relative "platform_gem"
require_relative "precompiled_rubies"
require_relative "released_gems"

# Each gem's precompiled gem for this platform, holding an extension for
# each Ruby tasks/precompiled_rubies.yml lists here
# (docs/contributors/design/repository.md, "Precompiled gems"). Both run on
# the platform's host Ruby, and find the others in tmp/rubies, where ruby
# tasks/precompiled_rubies.rb install puts them. Neither task is in the
# gate: the build compiles the extension from the source gem, and the
# check installs what it built. Nothing here tags, releases, or pushes a
# gem anywhere.
#
# A gem that needs another (FerroGem#needs) depends on it, so its
# precompiled gem installs only beside that gem's: its build first builds the
# precompiled gem of each gem it needs, as a prerequisite, which Rake runs
# once however many gems need it, then compiles with them installed, and its
# check installs them with it (docs/contributors/design/repository.md,
# "Precompiled gems").
#
# FERRO_CARGO_TARGET names a folder in which the build keeps Cargo's output
# for the gems built after it and for the next build
# (PlatformGem#cargo_target_for); CI's builds name one, and those of two
# platforms restore it from a cache. Without it each compile builds from
# scratch, as RubyGems does.
namespace :package do
  # The Rubies of this platform's list, each as PlatformGem::Ruby.
  precompiled_rubies = lambda do
    PrecompiledRubies.new.executables(PrecompiledRubies.platform).map do |entry, executable|
      ruby = PlatformGem::Ruby.of(executable)
      unless ruby.abi == entry.abi
        raise PrecompiledRubies::Failure, "#{executable} has ABI #{ruby.abi}, not the #{entry.abi} the list gives Ruby #{entry.id}"
      end

      ruby
    end
  end

  namespace :native do
    FERRO_GEMS.each do |gem|
      desc "Build #{gem.name}'s precompiled gem for this platform and its Rubies into pkg/ ([REF] builds that tag's sources)"
      task gem.short_name, [:ref] => gem.needs.map { |needed| "package:native:#{needed}" } do |_task, args|
        rubies = precompiled_rubies.call
        Dir.mktmpdir("ferro-native") do |work|
          source = PlatformGem.source_gem(root: Dir.pwd, dir: gem.dir, gemspec: "#{gem.name}.gemspec", work:,
            ref: args[:ref].to_s.empty? ? nil : args[:ref])
          dependencies = PlatformGem.needed(Gem::Package.new(source).spec, "pkg", PrecompiledRubies.platform)
          target = PackageCheck::Target.of(gem)
          package = PlatformGem.new(source:, extension: target.extension, rubies:, reuse: target.reuse,
            cargo_target: ENV.fetch("FERRO_CARGO_TARGET", nil), dependencies:,
            system_libraries: (SystemLibraries.new if gem.system_libraries)).build("pkg")
          puts "✅ Built #{File.join('pkg', File.basename(package))}, sha256 #{Digest::SHA256.file(package).hexdigest}"
        end
      rescue PlatformGem::Failure, PrecompiledRubies::Failure => e
        abort "❌ #{e.message}"
      end
    end
  end

  # Builds nothing, so it checks a gem built on another machine as well as
  # one package:native built here, with the precompiled gems it depends on
  # from the folder it is in. Then it checks the gem with the releases people
  # have, which it downloads from GitHub (CompatibilityCheck).
  namespace :deliver do
    released = ReleasedGems.new(PrecompiledRubies.platform)
    FERRO_GEMS.each do |gem|
      desc "Install #{gem.name}'s precompiled gems given (default pkg/ ones for this platform) with no Rust on PATH, " \
        "and load each, on each Ruby of this platform"
      task gem.short_name do |_task, args|
        platform = PrecompiledRubies.platform
        files = args.extras.empty? ? Dir.glob("pkg/#{gem.name}-[0-9]*-#{platform}.gem") : args.extras
        abort "❌ no precompiled gem of #{gem.name} for #{platform} in pkg/; run rake package:native:#{gem.short_name}" if files.empty?

        rubies = precompiled_rubies.call
        target = PackageCheck::Target.of(gem)
        files.each do |file|
          puts "#{File.basename(file)}: sha256 #{Digest::SHA256.file(file).hexdigest}"
          dependencies = PlatformGem.needed(Gem::Package.new(file).spec, File.dirname(file), platform)
          PackageCheck.new(root: Dir.pwd, gems: [target]).precompiled(target, file, rubies: rubies.map(&:executable),
            abis: rubies.map(&:abi), dependencies:)
          CompatibilityCheck.new(root: Dir.pwd, released:, rubies:, folder: File.dirname(file), platform:).check(gem, file)
        end
      rescue CompatibilityCheck::Failure, PackageCheck::Failure, PlatformGem::Failure, PrecompiledRubies::Failure => e
        abort "❌ #{e.message}"
      end
    end
  end
end
