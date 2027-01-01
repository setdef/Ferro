# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "json"
require "open3"

# The crates that a build of a gem's extension links, as Cargo resolves them
# from the gem's lockfile: what a gem's license notices list
# (FerroStdNotices).
class FerroStdCrates
  # Raised when Cargo can't say what a build links; the message says why.
  class Failure < StandardError; end

  # Asks Cargo for the crates of the crate whose Cargo.toml is at +manifest+,
  # built for +target+, or for rustc's host without one, with +options+,
  # Cargo's own flags for the features and the lockfile, in the environment
  # +env+.
  #
  # cargo metadata alone overstates what is linked: its graph keeps a crate
  # that only a weak feature names (ferro-url's url keeps serde through
  # "serde?/std"), which Cargo does not compile. The build compiles what
  # <tt>cargo tree --edges normal</tt> lists, so the result holds the
  # packages and edges among those and no others. Cargo downloads only what a
  # build for the target compiles, so both are asked for that target.
  def self.of(manifest, target: nil, options: ["--locked"], env: {})
    target ||= host_target(env)
    ask = -> (command, *flags) { run(env, "cargo", command, "--manifest-path", manifest, *options, *flags) }
    metadata = JSON.parse(ask.call("metadata", "--format-version", "1", "--filter-platform", target))
    tree = ask.call("tree", "--target", target, "--edges", "normal", "--prefix", "none", "--format", "{p}")
    new(metadata, manifest, tree.lines.filter_map { |line| line.match(/\A(\S+) v(\S+)/)&.captures }.uniq)
  end

  # The target triple rustc builds for by default, from <tt>rustc -vV</tt>.
  def self.host_target(env)
    output = run(env, ENV.fetch("RUSTC", "rustc"), "-vV")
    output[/^host: (\S+)$/, 1] or raise Failure, "rustc -vV names no host in:\n#{output}"
  end
  private_class_method :host_target

  # What a command prints on standard output. What it prints on standard
  # error, as Cargo does for each download, goes where this process's does.
  def self.run(env, *command)
    output, status = Open3.capture2(env, *command)
    raise Failure, "#{command.join(' ')} failed" unless status.success?

    output
  rescue SystemCallError => e
    raise Failure, "#{command.first} did not run: #{e.message}"
  end
  private_class_method :run

  # [metadata] What <tt>cargo metadata</tt> prints, parsed.
  # [manifest] The path of the extension's Cargo.toml.
  # [compiled] The name and version of each package the build compiles.
  def initialize(metadata, manifest, compiled)
    @packages = metadata.fetch("packages")
      .select { |package| compiled.include?([package["name"], package["version"]]) }
      .to_h { |package| [package["id"], package] }
    @nodes = metadata.fetch("resolve").fetch("nodes").to_h { |node| [node["id"], node] }
    @manifest = manifest
  end

  # The packages that the extension's crate links, as cargo metadata gives
  # them, without that crate: those its normal dependencies reach, less proc
  # macros, which run in the compiler, and what only they reach.
  def linked
    seen = { root => true }
    queue = [root]
    until queue.empty?
      links_of(queue.shift).each do |id|
        next if seen[id]

        seen[id] = true
        queue << id
      end
    end
    @packages.values_at(*seen.keys.drop(1))
  end

  private def root
    @root ||= @packages.values.find { |package| real_path(package["manifest_path"]) == real_path(@manifest) }&.fetch("id") or
      raise Failure, "cargo metadata names no package at #{@manifest}"
  end

  # The ids of the packages that the one at +id+ itself links.
  private def links_of(id)
    normal = @nodes.fetch(id).fetch("deps").select { |dep| dep["dep_kinds"].any? { |kind| kind["kind"].nil? } }
    normal.map { |dep| dep["pkg"] }.select do |dependency|
      package = @packages[dependency]
      package && package["targets"].none? { |target| target["kind"].include?("proc-macro") }
    end
  end

  # +path+ with its symlinks resolved, since Cargo reports the resolved
  # path (macOS's temporary folders are under /var, a link to /private/var)
  # of a manifest the caller named by the unresolved one.
  private def real_path(path)
    File.realpath(path)
  rescue SystemCallError
    File.expand_path(path)
  end
end
