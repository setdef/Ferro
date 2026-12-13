# frozen_string_literal: true

require "digest"
require "tmpdir"
require_relative "package_check"
require_relative "platform_gem"
require_relative "precompiled_rubies"

# Each gem's precompiled gem for this platform, holding an extension for
# each Ruby tasks/precompiled_rubies.yml lists here
# (docs/contributors/design/repository.md, "Precompiled gems"). Both run on
# the platform's host Ruby, and find the others in tmp/rubies, where ruby
# tasks/precompiled_rubies.rb install puts them. Neither task is in the
# gate: the build compiles the extension from the source gem, and the
# check installs what it built. Nothing here tags, releases, or pushes a
# gem anywhere.
#
# FERRO_CARGO_TARGET names a folder in which the build keeps Cargo's output
# for the next build (PlatformGem#cargo_target_for); CI's precompiled job
# restores one from its cache. Without it each compile builds from scratch,
# as RubyGems does.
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

  # The precompiled gems in pkg/, for this platform, of the gems whose
  # shared libraries +gem+'s extension links (FerroGem#takes), which its
  # build and its check install first; package:native of each builds it.
  dependencies = lambda do |gem|
    platform = PrecompiledRubies.platform
    gem.takes.keys.map do |name|
      Dir.glob("pkg/#{name}-[0-9]*-#{platform}.gem").max_by { |file| File.mtime(file) } or
        raise PlatformGem::Failure, "#{gem.name} links #{name}'s library, and pkg/ holds no precompiled #{name} for " \
          "#{platform}; run rake package:native:#{FERRO_GEMS.find { |each| each.name == name }.short_name} first"
    end
  end

  namespace :native do
    FERRO_GEMS.each do |gem|
      desc "Build #{gem.name}'s precompiled gem for this platform and its Rubies into pkg/ ([REF] builds that tag's sources)"
      task gem.short_name, [:ref] do |_task, args|
        rubies = precompiled_rubies.call
        Dir.mktmpdir("ferro-native") do |work|
          source = PlatformGem.source_gem(root: Dir.pwd, dir: gem.dir, gemspec: "#{gem.name}.gemspec", work:,
            ref: args[:ref].to_s.empty? ? nil : args[:ref])
          package = PlatformGem.new(source:, extension: gem.extension, rubies:, reuse: gem.package_target.reuse,
            cargo_target: ENV.fetch("FERRO_CARGO_TARGET", nil), dependencies: dependencies.call(gem)).build("pkg")
          puts "✅ Built #{File.join('pkg', File.basename(package))}, sha256 #{Digest::SHA256.file(package).hexdigest}"
        end
      rescue PlatformGem::Failure, PrecompiledRubies::Failure => e
        abort "❌ #{e.message}"
      end
    end
  end

  # Builds nothing, so it checks a gem built on another machine as well as
  # one package:native built here.
  namespace :deliver do
    FERRO_GEMS.each do |gem|
      desc "Install #{gem.name}'s precompiled gems given (default pkg/ ones for this platform) with no Rust on PATH, " \
        "and load each, on each Ruby of this platform"
      task gem.short_name do |_task, args|
        platform = PrecompiledRubies.platform
        files = args.extras.empty? ? Dir.glob("pkg/#{gem.name}-[0-9]*-#{platform}.gem") : args.extras
        abort "❌ no precompiled gem of #{gem.name} for #{platform} in pkg/; run rake package:native:#{gem.short_name}" if files.empty?

        rubies = precompiled_rubies.call
        target = gem.package_target
        files.each do |file|
          puts "#{File.basename(file)}: sha256 #{Digest::SHA256.file(file).hexdigest}"
          PackageCheck.new(root: Dir.pwd, gems: [target]).precompiled(target, file, rubies: rubies.map(&:executable),
            abis: rubies.map(&:abi), dependencies: dependencies.call(gem))
        end
      rescue PackageCheck::Failure, PlatformGem::Failure, PrecompiledRubies::Failure => e
        abort "❌ #{e.message}"
      end
    end
  end
end
