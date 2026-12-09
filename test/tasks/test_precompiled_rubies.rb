# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "socket"
require "tmpdir"
require_relative "../../tasks/precompiled_rubies"

# Tests the list of the Rubies a precompiled gem holds an extension for
# (docs/contributors/design/repository.md, "Precompiled gems"), and how it
# gets a Ruby the build does not run on, with lists it writes and a server
# on the loopback interface, never the internet.
class TestPrecompiledRubies < Minitest::Test
  PLATFORMS = %w[
    arm64-darwin
    x86_64-linux-gnu
    aarch64-linux-gnu
    x86_64-linux-musl
    aarch64-linux-musl
    x64-mingw-ucrt
    aarch64-mingw-ucrt
].freeze

  def setup
    @dir = Dir.mktmpdir("precompiled_rubies")
    @out = StringIO.new
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  private def list(rubies, libyaml: { "url" => "https://example.com/yaml.tar.gz", "sha256" => "0" * 64 })
    path = File.join(@dir, "list.yml")
    File.write(path, YAML.dump("libyaml" => libyaml, "openssl" => libyaml.dup, "rubies" => rubies))
    PrecompiledRubies.new(path)
  end

  private def entry(id, abi, platforms, **ways)
    { "id" => id, "abi" => abi, "platforms" => platforms }.merge(ways.transform_keys(&:to_s))
  end

  # Every platform CI builds has one Ruby the build runs on, so the build
  # knows which Ruby runs it.
  def test_the_list_gives_every_platform_one_host_ruby
    rubies = PrecompiledRubies.new

    PLATFORMS.each do |platform|
      assert_equal 1, rubies.for(platform).count(&:host), platform
    end
  end

  # Ruby 4.0 is the oldest Ruby every gem supports.
  def test_the_list_gives_every_platform_ruby_4_0
    rubies = PrecompiledRubies.new

    PLATFORMS.each { |platform| assert_includes rubies.abis(platform), "4.0.0", platform }
  end

  def test_the_list_names_only_platforms_ci_builds
    assert_empty PrecompiledRubies.new.entries.flat_map(&:platforms).uniq - PLATFORMS
  end

  def test_an_id_listed_twice_is_refused
    error = assert_raises(PrecompiledRubies::Failure) do
      list([entry("4.0.10", "4.0.0", ["x86_64-linux-gnu"], host: true), entry("4.0.10", "4.0.1", ["arm64-darwin"], host: true)])
    end

    assert_match "lists Ruby 4.0.10 twice", error.message
  end

  def test_two_rubies_of_one_abi_on_a_platform_are_refused
    error = assert_raises(PrecompiledRubies::Failure) do
      list([entry("a", "4.0.0", ["x86_64-linux-gnu"], host: true), entry("b", "4.0.0", ["x86_64-linux-gnu"], host: true)])
    end

    assert_match "two Rubies with ABI 4.0.0 on x86_64-linux-gnu", error.message
  end

  def test_two_host_rubies_on_a_platform_are_refused
    error = assert_raises(PrecompiledRubies::Failure) do
      list([entry("a", "4.0.0", ["x86_64-linux-gnu"], host: true), entry("b", "4.1.0", ["x86_64-linux-gnu"], host: true)])
    end

    assert_match "more than one host Ruby on x86_64-linux-gnu", error.message
  end

  def test_a_ruby_with_no_way_to_get_it_on_a_platform_is_refused
    source = { "url" => "https://example.com/ruby.tar.gz", "sha256" => "0" * 64 }

    error = assert_raises(PrecompiledRubies::Failure) do
      list([entry("4.0.10", "4.0.0", %w[x86_64-linux-gnu x64-mingw-ucrt], source:)])
    end

    assert_match "gives Ruby 4.0.10 no rubyinstaller archive for x64-mingw-ucrt", error.message
  end

  def test_the_host_entry_is_the_running_ruby_and_the_others_are_in_their_folders
    rubies = list([
      entry("a", "4.1.0+5", ["x86_64-linux-gnu"], host: true),
      entry("b", "4.0.0", ["x86_64-linux-gnu"], source: { "url" => "u", "sha256" => "s" }),
])
    other = File.expand_path(File.join(@dir, "b", "bin", Gem.win_platform? ? "ruby.exe" : "ruby"))
    FileUtils.mkdir_p(File.dirname(other))
    File.write(other, "")

    executables = rubies.executables("x86_64-linux-gnu", dir: @dir, host: "/host/ruby", host_abi: "4.1.0+5")

    assert_equal({ "a" => "/host/ruby", "b" => other }, executables.transform_keys(&:id))
  end

  def test_a_build_on_another_ruby_than_the_host_is_refused
    rubies = list([entry("4.1.0-preview1", "4.1.0+5", ["x86_64-linux-gnu"], host: true)])

    error = assert_raises(PrecompiledRubies::Failure) do
      rubies.executables("x86_64-linux-gnu", dir: @dir, host: "/host/ruby", host_abi: "4.0.0")
    end

    assert_match "x86_64-linux-gnu's Ruby 4.1.0-preview1 has ABI 4.1.0+5, and this Ruby's is 4.0.0", error.message
  end

  def test_a_ruby_not_installed_is_refused
    rubies = list([entry("4.0.10", "4.0.0", ["x86_64-linux-gnu"], source: { "url" => "u", "sha256" => "s" })])

    error = assert_raises(PrecompiledRubies::Failure) { rubies.executables("x86_64-linux-gnu", dir: @dir) }

    assert_match "Ruby 4.0.10 is not in #{@dir}; run ruby tasks/precompiled_rubies.rb install", error.message
  end

  # A folder stamped with its entry's pins is the Ruby they name, so
  # install neither downloads nor builds it again.
  def test_install_leaves_a_ruby_whose_folder_has_its_pins
    source = { "url" => "http://127.0.0.1:9/ruby.tar.gz", "sha256" => "0" * 64 }
    windows = PLATFORMS.grep(/mingw/).to_h { |platform| [platform, source.dup] }
    rubies = list([entry("4.0.10", "4.0.0", ["x86_64-linux-gnu"], source:, rubyinstaller: windows)])
    FileUtils.mkdir_p(File.join(@dir, "4.0.10"))
    File.write(File.join(@dir, "4.0.10", PrecompiledRubies::STAMP), rubies.stamp(rubies.entries.first))

    assert_empty rubies.install("x86_64-linux-gnu", dir: @dir, out: @out)
  end

  def test_a_changed_pin_changes_the_stamp
    rubies = -> (sha256, libyaml: "y") do
      list([entry("4.0.10", "4.0.0", ["x86_64-linux-gnu"], source: { "url" => "u", "sha256" => sha256 })],
        libyaml: { "url" => "u", "sha256" => libyaml })
    end
    stamp = -> (listed) { listed.stamp(listed.entries.first) }

    refute_equal stamp.(rubies.("a")), stamp.(rubies.("b"))
    refute_equal stamp.(rubies.("a")), stamp.(rubies.("a", libyaml: "z"))
  end

  # Serves +body+ once on the loopback interface, and yields its URL.
  private def serving(body)
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      client = server.accept
      client.gets("\r\n\r\n")
      client.write("HTTP/1.1 200 OK\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
      client.close
    end
    yield "http://127.0.0.1:#{server.addr[1]}/ruby-0.0.0.tar.gz"
  ensure
    thread&.join(5)
    server&.close
  end

  def test_a_download_is_checked_against_its_sha256
    serving("the tarball") do |url|
      file = PrecompiledRubies.download(url, Digest::SHA256.hexdigest("the tarball"), @dir, out: @out)

      assert_equal "the tarball", File.read(file)
    end
  end

  def test_a_download_with_another_sha256_is_refused_and_not_kept
    serving("a changed tarball") do |url|
      error = assert_raises(PrecompiledRubies::Failure) do
        capture_io { PrecompiledRubies.download(url, "0" * 64, @dir, out: @out) }
      end

      assert_match "has SHA-256 #{Digest::SHA256.hexdigest('a changed tarball')}, not the #{'0' * 64}", error.message
      assert_match "#{'0' * 64} tasks/precompiled_rubies.yml pins", error.message
      assert_empty Dir.children(@dir)
    end
  end

  # tasks/windows_ruby.rb downloads through it too, and its pins are in
  # another file.
  def test_a_refused_download_names_the_file_that_pins_it_where_it_is_told
    serving("a changed tarball") do |url|
      error = assert_raises(PrecompiledRubies::Failure) do
        capture_io { PrecompiledRubies.download(url, "0" * 64, @dir, out: @out, pinned_in: "tasks/other.yml") }
      end

      assert_match "#{'0' * 64} tasks/other.yml pins", error.message
    end
  end

  def test_a_download_already_there_is_not_fetched_again
    File.write(File.join(@dir, "ruby-0.0.0.tar.gz"), "kept")

    file = PrecompiledRubies.download("http://127.0.0.1:9/ruby-0.0.0.tar.gz", Digest::SHA256.hexdigest("kept"), @dir)

    assert_equal "kept", File.read(file)
  end

  def test_a_platform_names_no_darwin_version_and_names_linux_s_c_library
    assert_equal "arm64-darwin", PrecompiledRubies.platform(Gem::Platform.new("arm64-darwin-24"), "darwin24").to_s
    assert_equal "x86_64-linux-gnu", PrecompiledRubies.platform(Gem::Platform.new("x86_64-linux"), "linux-gnu").to_s
    assert_equal "aarch64-linux-musl", PrecompiledRubies.platform(Gem::Platform.new("aarch64-linux-musl"), "linux-musl").to_s
    assert_equal "x64-mingw-ucrt", PrecompiledRubies.platform(Gem::Platform.new("x64-mingw-ucrt"), "mingw32").to_s
  end
end
