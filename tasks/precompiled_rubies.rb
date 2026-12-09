# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "digest"
require "etc"
require "fileutils"
require "json"
require "net/http"
require "open3"
require "rbconfig"
require "tmpdir"
require "uri"
require "yaml"

# The Rubies a precompiled gem holds an extension for, on each platform, as
# tasks/precompiled_rubies.yml lists them
# (docs/contributors/design/repository.md, "Precompiled gems"), and the
# Rubies themselves: it installs each one the build does not run on into a
# folder of its own, checked against the SHA-256 the list holds.
#
# It needs only Ruby's standard library, since it runs before the bundle
# exists, in CI's jobs and inside the containers that build the Linux gems:
#
#   ruby tasks/precompiled_rubies.rb install [DIR]
#
# installs this platform's Rubies into DIR (tmp/rubies by default), and
# does nothing for one already there.
class PrecompiledRubies
  # Raised when the list is wrong, or a Ruby cannot be had; the message
  # says why.
  class Failure < StandardError; end

  # The list.
  LIST = File.join(__dir__, "precompiled_rubies.yml")

  # Where the Rubies go, below the repository.
  DIR = File.join("tmp", "rubies")

  # The file in a Ruby's folder that says which entry put it there, so a
  # changed pin builds it again.
  STAMP = ".ferro-precompiled-ruby"

  # How long a download may take, in seconds.
  DOWNLOAD_TIMEOUT = 600

  # One Ruby of the list.
  #
  # [id] Its name, and the name of its folder.
  # [abi] RbConfig::CONFIG["ruby_version"] on it: the name of the folder
  #   its extension takes in a gem.
  # [platforms] The precompiled gems' platforms that hold an extension for it.
  # [host] Whether the build runs on it.
  # [source] Its source tarball's +url+ and +sha256+, or nil.
  # [rubyinstaller] RubyInstaller's archive's +url+ and +sha256+ for each
  #   Windows platform.
  class Entry < Data.define(:id, :abi, :platforms, :host, :source, :rubyinstaller); end

  # The name RubyGems gives a precompiled gem's platform: the running
  # Ruby's, with no darwin version, and with the C library on Linux
  # (PlatformGem#platform says why).
  def self.platform(local = Gem::Platform.local, host_os = RbConfig::CONFIG["host_os"])
    case local.os
    when "darwin" then Gem::Platform.new([local.cpu, "darwin", nil])
    when "linux" then Gem::Platform.new([local.cpu, "linux", host_os.to_s.include?("musl") ? "musl" : "gnu"])
    else local
    end
  end

  attr_reader :libyaml, :openssl, :entries

  # Reads +list+, failing on an entry that is not whole.
  def initialize(list = LIST)
    data = YAML.safe_load_file(list)
    @libyaml = data.fetch("libyaml")
    @openssl = data.fetch("openssl")
    @entries = data.fetch("rubies").map do |entry|
      Entry.new(id: entry.fetch("id").to_s, abi: entry.fetch("abi").to_s, platforms: entry.fetch("platforms"),
        host: entry.fetch("host", false), source: entry["source"], rubyinstaller: entry.fetch("rubyinstaller", {}))
    end
    check
  end

  # The entries for +platform+, in the list's order.
  def for(platform)
    entries.select { |entry| entry.platforms.include?(platform.to_s) }
  end

  # The ABIs a precompiled gem for +platform+ holds.
  def abis(platform)
    self.for(platform).map(&:abi)
  end

  # The Ruby executable of each entry for +platform+, by entry: +host+ (the
  # Ruby running this) for the host's entry, and the one in +dir+ for the
  # rest. Fails when the host is not the platform's host Ruby, or a Ruby
  # is not installed.
  def executables(platform, dir: DIR, host: RbConfig.ruby, host_abi: RbConfig::CONFIG["ruby_version"])
    self.for(platform).to_h do |entry|
      if entry.host
        unless entry.abi == host_abi
          raise Failure, "#{platform}'s Ruby #{entry.id} has ABI #{entry.abi}, and this Ruby's is #{host_abi}; " \
            "run the build on #{entry.id}"
        end

        [entry, host]
      else
        executable = executable(entry, dir)
        raise Failure, "Ruby #{entry.id} is not in #{dir}; run ruby tasks/precompiled_rubies.rb install" unless File.file?(executable)

        [entry, executable]
      end
    end
  end

  # What +entry+'s folder is stamped with: every pin its Ruby is made
  # from, its own and the libraries a build from source compiles in, so
  # that changing one makes it again.
  def stamp(entry)
    Digest::SHA256.hexdigest(JSON.generate([entry.id, entry.abi, entry.source, entry.rubyinstaller, libyaml, openssl]))
  end

  # Installs into +dir+ every Ruby of +platform+ that the build does not
  # run on and +dir+ lacks, and returns their ids.
  def install(platform, dir: DIR, out: $stdout)
    self.for(platform).reject(&:host).filter_map do |entry|
      folder = File.join(dir, entry.id)
      stamp = File.join(folder, STAMP)
      next if File.file?(stamp) && File.read(stamp) == stamp(entry)

      FileUtils.rm_rf(folder)
      if Gem.win_platform?
        unpack_rubyinstaller(entry, platform, folder, dir, out)
      else
        build_from_source(entry, folder, dir, out)
      end
      verify(entry, executable(entry, dir))
      File.write(stamp, stamp(entry))
      out.puts "Installed Ruby #{entry.id} (#{entry.abi}) in #{folder}"
      entry.id
    end
  end

  # The path a non-host Ruby's executable takes in +dir+.
  def executable(entry, dir)
    File.expand_path(File.join(dir, entry.id, "bin", Gem.win_platform? ? "ruby.exe" : "ruby"))
  end

  # The file +url+ names, in +dir+, downloaded unless a copy with +sha256+
  # is there, and checked against +sha256+, which the file +pinned_in+
  # pins.
  def self.download(url, sha256, dir, out: $stdout, pinned_in: "tasks/precompiled_rubies.yml")
    file = File.join(dir, File.basename(URI(url).path))
    return file if File.file?(file) && Digest::SHA256.file(file).hexdigest == sha256

    FileUtils.mkdir_p(dir)
    warn "Downloading #{url}"
    fetch(URI(url), "#{file}.part")
    actual = Digest::SHA256.file("#{file}.part").hexdigest
    unless actual == sha256
      FileUtils.rm_f("#{file}.part")
      raise Failure, "#{url} has SHA-256 #{actual}, not the #{sha256} #{pinned_in} pins"
    end
    File.rename("#{file}.part", file)
    out.puts "Checked #{File.basename(file)} against its SHA-256"
    file
  end

  # Writes what +uri+ serves to +path+, following up to five redirects.
  def self.fetch(uri, path, redirects = 5)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 30, read_timeout: 120) do |http|
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + DOWNLOAD_TIMEOUT
      http.request(Net::HTTP::Get.new(uri)) do |response|
        case response
        when Net::HTTPRedirection
          raise Failure, "#{uri} redirects too often" if redirects.zero?

          return fetch(URI.join(uri, response["location"]), path, redirects - 1)
        when Net::HTTPSuccess
          File.open(path, "wb") do |file|
            response.read_body do |chunk|
              raise Failure, "#{uri} took more than #{DOWNLOAD_TIMEOUT} seconds" if
                Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

              file.write(chunk)
            end
          end
        else
          raise Failure, "#{uri} answered #{response.code} #{response.message}"
        end
      end
    end
  end

  # Fails on a list another part of the build could not read: an id used
  # twice, two entries of one platform with one ABI, more than one host
  # entry on a platform, or an entry with no way to get its Ruby there.
  private def check
    ids = entries.map(&:id)
    duplicate = ids.find { |id| ids.count(id) > 1 }
    raise Failure, "#{LIST} lists Ruby #{duplicate} twice" if duplicate

    entries.flat_map(&:platforms).uniq.each do |platform|
      listed = self.for(platform)
      abis = listed.map(&:abi)
      abi = abis.find { |name| abis.count(name) > 1 }
      raise Failure, "#{LIST} lists two Rubies with ABI #{abi} on #{platform}" if abi
      raise Failure, "#{LIST} lists more than one host Ruby on #{platform}" if listed.count(&:host) > 1

      listed.reject(&:host).each do |entry|
        windows = Gem::Platform.new(platform).os.start_with?("mingw")
        way = windows ? entry.rubyinstaller[platform] : entry.source
        raise Failure, "#{LIST} gives Ruby #{entry.id} no #{windows ? 'rubyinstaller archive' : 'source'} for #{platform}" unless way
      end
    end
  end

  # Builds +entry+ from its source tarball, with the libyaml psych compiles
  # in and an OpenSSL its openssl extension links statically, which
  # RubyGems loads to install a gem, as a static Ruby that finds its files
  # from where it is (--enable-load-relative), so the folder can move, with
  # no documentation and no JIT, which an extension's build does not use.
  private def build_from_source(entry, folder, dir, out)
    downloads = File.join(dir, "downloads")
    tarball = self.class.download(entry.source.fetch("url"), entry.source.fetch("sha256"), downloads, out:)
    yaml = self.class.download(libyaml.fetch("url"), libyaml.fetch("sha256"), downloads, out:)
    ssl = self.class.download(openssl.fetch("url"), openssl.fetch("sha256"), downloads, out:)
    Dir.mktmpdir("ferro-ruby", File.expand_path(dir)) do |work|
      [tarball, yaml, ssl].each { |file| run!(out, "tar", "-xzf", File.expand_path(file), chdir: work) }
      unpacked = Dir.children(work).map { |name| File.join(work, name) }.select { |path| File.directory?(path) }
      yaml_dir = unpacked.find { |path| File.basename(path).start_with?("yaml-") }
      ssl_dir = unpacked.find { |path| File.basename(path).start_with?("openssl-") }
      ruby_dir = (unpacked - [yaml_dir, ssl_dir]).first
      raise Failure, "#{File.basename(tarball)} holds no configure script" unless ruby_dir && File.file?(File.join(ruby_dir, "configure"))
      raise Failure, "the libyaml or OpenSSL tarball holds no source folder" unless yaml_dir && ssl_dir

      ssl_prefix = File.join(work, "openssl")
      run!(out, "perl", "./Configure", "--prefix=#{ssl_prefix}", "--libdir=lib", "no-shared", "no-tests", "no-docs",
        chdir: ssl_dir)
      run!(out, "make", "-j#{Etc.nprocessors}", chdir: ssl_dir)
      run!(out, "make", "install_sw", chdir: ssl_dir)
      run!(out, "./configure", "--prefix=#{File.expand_path(folder)}", "--enable-load-relative", "--disable-install-doc",
        "--disable-yjit", "--disable-zjit", "--with-libyaml-source-dir=#{yaml_dir}", "--with-openssl-dir=#{ssl_prefix}",
        chdir: ruby_dir)
      run!(out, "make", "-j#{Etc.nprocessors}", chdir: ruby_dir)
      run!(out, "make", "install", chdir: ruby_dir)
    end
  end

  # Unpacks RubyInstaller's archive for +platform+, whose one folder holds
  # the Ruby, into +folder+, with the tar of Windows 10 and later, whose
  # libarchive reads 7-Zip archives.
  private def unpack_rubyinstaller(entry, platform, folder, dir, out)
    archive = entry.rubyinstaller.fetch(platform.to_s)
    file = self.class.download(archive.fetch("url"), archive.fetch("sha256"), File.join(dir, "downloads"), out:)
    Dir.mktmpdir("ferro-ruby", File.expand_path(dir)) do |work|
      run!(out, File.join(ENV.fetch("SystemRoot", "C:/Windows"), "System32", "tar.exe"), "-xf", File.expand_path(file), chdir: work)
      unpacked = Dir.children(work).map { |name| File.join(work, name) }.select { |path| File.directory?(path) }
      raise Failure, "#{File.basename(file)} does not hold one folder" unless unpacked.size == 1

      File.rename(unpacked.first, folder)
    end
  end

  # Fails unless +executable+ runs, reports +entry+'s ABI, and has the
  # zlib, psych, and openssl that RubyGems needs to install a gem.
  private def verify(entry, executable)
    output, status = Open3.capture2e(executable, "-rzlib", "-rpsych", "-ropenssl", "-e",
      'print RbConfig::CONFIG["ruby_version"]')
    raise Failure, "Ruby #{entry.id} does not run with zlib, psych, and openssl:\n#{output}" unless status.success?
    raise Failure, "Ruby #{entry.id} has ABI #{output}, not the #{entry.abi} the list gives it" unless output == entry.abi
  end

  private def run!(out, *command, chdir:)
    output, status = Open3.capture2e(*command, chdir:)
    out.puts output
    raise Failure, "#{command.join(' ')} failed in #{chdir}" unless status.success?
  end
end

if $PROGRAM_NAME == __FILE__
  command, dir = ARGV
  abort "usage: ruby tasks/precompiled_rubies.rb install [DIR]" unless command == "install" && ARGV.size <= 2
  begin
    PrecompiledRubies.new.install(PrecompiledRubies.platform, dir: dir || PrecompiledRubies::DIR)
  rescue PrecompiledRubies::Failure => e
    abort "precompiled_rubies.rb: #{e.message}"
  end
end
