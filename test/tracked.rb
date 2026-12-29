# frozen_string_literal: true

require "open3"

# What the repository lists, as opposed to what its folders hold. A build
# machine's workspace keeps untracked, ignored build output between runs,
# among it a folder an earlier commit's gem left under gems/, so a test that
# globs the working tree for the repository's gems or their files gets an
# answer that depends on the workspace. Such a test reads these instead.
module Tracked
  # The files git lists under +root+ that match +pathspecs+, each as a path
  # relative to +root+, sorted. A pathspec's * stops at a slash and ** crosses
  # slashes, as in Dir.glob.
  def self.files(root, *pathspecs)
    magic = pathspecs.map { |pathspec| ":(glob)#{pathspec}" }
    listing, errors, status = Open3.capture3("git", "ls-files", "-z", "--", *magic, chdir: root)
    raise "git ls-files failed: #{errors}" unless status.success?

    listing.split("\0").sort
  end

  # The gems' folders under +root+, each relative to it: every folder under
  # gems/ that git lists a file in, so a gem folder that lacks a file a test
  # looks for is still one.
  def self.gem_dirs(root)
    files(root, "gems/*/**").map { |path| path.split("/").first(2).join("/") }.uniq
  end
end
