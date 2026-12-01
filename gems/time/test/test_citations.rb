# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# Every link the docs give to a crate's source, as
# <tt>[src/date.rs:130-174](https://docs.rs/crate/time/0.3.55/source/src/date.rs#130-174)</tt>,
# names the version Cargo.lock pins, a file or folder the crate has there,
# and lines inside that file, and its text says what its address does. The
# line numbers fit one release, so a bump of the crate that moves them
# fails here instead of sending a reader to the wrong lines.
class TestCitations < Minitest::Test
  # One link: where it is, its text, and what its address names.
  Link = Data.define(:where, :text, :crate, :version, :path, :first, :last)

  LINK = %r{\[([^\]]*)\]\(https://docs\.rs/crate/([a-z_-]+)/([^/]+)/source/([^)#\s]*)(?:#(\d+)(?:-(\d+))?)?\)}

  # Each link in the gem's signatures and README.
  def self.links
    files = Dir.glob(File.join(TimeSuite::ROOT, "sig", "**", "*.rbs")) << File.join(TimeSuite::ROOT, "README.rdoc")
    files.flat_map do |file|
      File.readlines(file).each_with_index.flat_map do |line, index|
        line.scan(LINK).map do |text, crate, version, path, first, last|
          Link.new(where: "#{file.delete_prefix("#{TimeSuite::ROOT}/")}:#{index + 1}", text:, crate:, version:,
            path:, first: first&.to_i, last: (last || first)&.to_i)
        end
      end
    end
  end

  def test_the_links_are_many
    assert_operator self.class.links.size, :>, 800
  end

  def test_each_link_names_the_locked_version
    self.class.links.each do |link|
      assert_equal locked(link.crate), link.version, "#{link.where}: #{link.crate} #{link.version}"
    end
  end

  def test_each_link_names_a_file_or_folder_the_crate_has
    self.class.links.each do |link|
      assert File.exist?(File.join(TimeSuite.crate_dir(link.crate), link.path)),
        "#{link.where}: #{link.crate} #{link.version} has no #{link.path}"
    end
  end

  def test_each_range_stays_inside_its_file
    self.class.links.select(&:first).each do |link|
      size = File.foreach(File.join(TimeSuite.crate_dir(link.crate), link.path)).count
      assert_operator link.first, :>=, 1, link.where
      assert_operator link.first, :<=, link.last, link.where
      assert_operator link.last, :<=, size, "#{link.where}: #{link.path} has #{size} lines"
    end
  end

  # A text such as <tt>src/date.rs:130-174</tt>, or its last part,
  # <tt>date.rs:130-174</tt>, names the address it links.
  def test_each_link_says_what_it_names
    self.class.links.each do |link|
      shown = link.text[/\S+\.rs(?::\d+(?:-\d+)?)?\z/] or next
      range = link.first && ((link.first == link.last) ? ":#{link.first}" : ":#{link.first}-#{link.last}")
      named = "#{link.path}#{range}"
      assert named == shown || named.end_with?("/#{shown}"), "#{link.where}: #{shown} links #{named}"
    end
  end

  private def locked(crate)
    File.read(File.join(TimeSuite::ROOT, "Cargo.lock"))[/^name = "#{Regexp.escape(crate)}"\nversion = "([^"]+)"$/, 1]
  end
end
