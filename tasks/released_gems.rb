# frozen_string_literal: true

require "fileutils"
require "open3"
require "rubygems/package"
require_relative "precompiled_rubies"

# Ferro's releases on GitHub, which has every release that went out, where
# RubyGems.org may still lack one: the versions of each gem, and its
# precompiled gem for a platform, kept in a folder once downloaded.
class ReleasedGems
  # Raised when GitHub doesn't answer, or has no such file; the message says
  # which.
  class Failure < StandardError; end

  # The repository whose releases these are.
  REPOSITORY = "https://github.com/setdef/Ferro"

  # Where the downloads go, below the repository.
  DIR = File.join("tmp", "released")

  # How long git waits for GitHub: it gives up on a connection that moves
  # less than a kilobyte a second for 30 seconds.
  LIMITS = { "GIT_HTTP_LOW_SPEED_LIMIT" => "1000", "GIT_HTTP_LOW_SPEED_TIME" => "30" }.freeze

  # [platform] The platform of the precompiled gems.
  def initialize(platform, dir: DIR)
    @platform = platform
    @dir = dir
    @specs = {}
  end

  # The released versions of the gem named +name+, each as a Gem::Version,
  # from the oldest.
  def versions(name)
    tags.fetch(name, [])
  end

  # The newest release of the gem named +name+ that is no newer than
  # +version+, or +nil+: +version+ itself once it is released.
  def newest(name, version)
    versions(name).reject { |each| each > version }.last
  end

  # The path of the precompiled gem of +name+'s release +version+.
  def file(name, version)
    base = "#{name}-#{version}-#{@platform}.gem"
    path = File.join(@dir, base)
    return path if File.file?(path)

    FileUtils.mkdir_p(@dir)
    url = "#{REPOSITORY}/releases/download/#{name}/v#{version}/#{base}"
    warn "Downloading #{url}"
    PrecompiledRubies.fetch(URI(url), "#{path}.part")
    File.rename("#{path}.part", path)
    path
  rescue PrecompiledRubies::Failure, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise Failure, "#{base} could not be had from Ferro's releases: #{e.message}"
  end

  # The specification of +name+'s release +version+.
  def spec(name, version)
    @specs[[name, version]] ||= Gem::Package.new(file(name, version)).spec
  end

  # Each gem's released versions, by its name, from the tags of the releases,
  # such as <tt>ferro-url/v0.11.4</tt>.
  private def tags
    @tags ||= begin
      warn "Listing the tags of #{REPOSITORY}"
      output, errors, status = Open3.capture3(LIMITS, "git", "ls-remote", "--tags", "--refs", REPOSITORY, "ferro-*/v*")
      raise Failure, "git ls-remote #{REPOSITORY} failed: #{errors}" unless status.success?

      output.scan(%r{refs/tags/([^/]+)/v(\S+)$}).group_by(&:first)
        .transform_values { |pairs| pairs.map { |_, version| Gem::Version.new(version) }.sort }
    end
  end
end
