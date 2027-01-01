# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# What the crates in a compiled gem ask to travel with a binary: the license
# each declares, with the copyright notices and the NOTICE and PATENTS files
# that its package holds, and the text of each license that the gem's own
# files aren't under. A source gem holds only its own code, and Cargo
# downloads the crates as the gem compiles. The build of a precompiled gem
# (tasks/platform_gem.rb) and an install from source (FerroStdNoticesInstall)
# both write them, so an app finds the same in either
# (gems/std/docs/contributors/design.md, "License notices").
class FerroStdNotices
  # Raised when no package holds the text of a license that the crates are
  # under; the message says which were searched.
  class Missing < StandardError; end

  # The name of the file that lists the crates. Nokogiri's precompiled gems
  # name theirs the same.
  FILE = "LICENSE-DEPENDENCIES.md"

  # The files of a package that hold its copyright notices, NOTICE text,
  # and patent license, which a binary distribution passes on (MIT and the
  # BSD licenses: the copyright notice; Apache-2.0, section 4(d): the
  # NOTICE file; the Alliance for Open Media Patent License 1.0, section
  # 1.2.1: its own text, which rav1e holds in PATENTS).
  NOTICE_FILES = /\A(LICEN[CS]E|COPYING|COPYRIGHT|NOTICE|PATENTS|UNLICENSE)/i

  # The files of NOTICE_FILES that the notices quote whole.
  QUOTED_FILES = /\A(NOTICE|PATENTS)/i

  # The folders of a package whose files are not part of the code it links.
  UNLINKED_FOLDERS = %w[tests test benches examples fuzz target].freeze

  # The extensions of source files, which a file named like "licenses.rs" is.
  SOURCE_EXTENSIONS = /\A\.(rs|rb|c|h|cc|cpp|py|js|json|toml|lock|yml|yaml)\z/i

  # A copyright line: it begins with "Copyright" or the symbol, as a holder's
  # notice does, not with the license's own talk of "copyright notice" or
  # "copyright license", and it is no placeholder from a license's appendix
  # ("Copyright [yyyy] [name of copyright owner]").
  COPYRIGHT_LINE = /\A(Copyright\b(?!\s+(notice|license|owner|holder|and|in|of)\b)|\u00a9)(?!.*(yyyy|<year>|\[year\]))/

  # [packages] The packages the extension links, as cargo metadata gives each
  #   (FerroStdCrates#linked).
  # [shipped] The SPDX identifiers of the license texts that the gem has.
  def initialize(packages, shipped)
    @packages = packages
    @shipped = shipped
  end

  # How many crates the notices are for.
  def size
    @packages.size
  end

  # The licenses a compiled extension carries whose text the gem lacks: a
  # Hash of each SPDX identifier to the packages that are under it. A crate
  # under "A OR B" needs nothing when the gem has either text, and one under
  # "A AND B" needs both.
  def missing_licenses
    @packages.each_with_object({}) do |package, missing|
      license_terms(package["license"].to_s).each do |alternatives|
        next if alternatives.intersect?(@shipped)

        (missing[alternatives.first] ||= []) << package
      end
    end
  end

  # The first of +packages+ whose files hold the text of +license+, and that
  # text. A crate that ships none is passed over for the next under the same
  # license, so only when none ships it does this raise Missing.
  def license_source(license, packages)
    packages.each do |package|
      text = license_text(package, license)
      return [package, text] if text
    end
    raise Missing, "no license file for #{license} is in the package of " \
      "#{packages.map { |package| "#{package['name']} #{package['version']}" }.join(', ')}"
  end

  # The text of FILE: for each crate, in name order, its name, version,
  # license expression, authors, and repository, and what its package holds:
  # the copyright lines of its LICENSE, COPYING, and COPYRIGHT files, and
  # the whole of its NOTICE and PATENTS files and of the license files it
  # holds below its top level (extra_license_files), quoted and never
  # supplied. A crate whose package holds no copyright line says so.
  def to_s
    intro = "This gem's compiled extension links the #{size} crates below. Each is listed with the " \
      "license it declares and the copyright notices, NOTICE files, and PATENTS files its package holds, quoted as " \
      "they are there."
    sorted = @packages.sort_by { |package| [package["name"], package["version"]] }
    ["# Third-party notices", intro, *sorted.map { |package| section(package) }].join("\n\n") << "\n"
  end

  # One crate's section of the notices file.
  private def section(package)
    lines = ["## #{package['name']} #{package['version']}", ""]
    lines << "License: #{package['license'] || package['license_file'] || 'none declared'}"
    authors = Array(package["authors"])
    lines << "Authors: #{authors.join(', ')}" unless authors.empty?
    lines << "Repository: #{package['repository']}" if package["repository"]
    dir = File.dirname(package["manifest_path"])
    held = Dir.children(dir).sort.grep(NOTICE_FILES).select { |name| File.file?(File.join(dir, name)) }
    notices, others = held.partition { |name| name.match?(QUOTED_FILES) }
    copyrights = others.flat_map do |name|
      File.read(File.join(dir, name), encoding: "UTF-8").scrub.lines.map(&:strip).grep(COPYRIGHT_LINE).map do |line|
        [name, line]
      end
    end.uniq(&:last)
    lines << "" << "No copyright notice is in the package's license files." if copyrights.empty?
    copyrights.group_by(&:first).each do |name, found|
      lines << "" << "Copyright notices, from #{name}:" << "" << found.map { |_, line| "- #{line}" }
    end
    (notices + extra_license_files(dir, notices)).each do |name|
      text = File.read(File.join(dir, name), encoding: "UTF-8").scrub.strip
      fence = "`" * [3, text.scan(/`+/).map(&:size).max.to_i + 1].max
      lines << "" << "#{name}:" << "" << "#{fence}text" << text << fence
    end
    lines.join("\n")
  end

  # The license files a package at +dir+ holds below its top level, as paths
  # relative to +dir+, in name order: a LICENSE, COPYING, UNLICENSE,
  # NOTICE, or PATENTS file in a folder of its own (a crate's <tt>third-party/</tt>,
  # <tt>LICENSES/</tt>, or the folder of code it vendors), and any file its
  # top-level +notices+ name by its path. Its top-level files are covered by
  # its license expression and its copyright lines, but a crate under MIT
  # that takes some code under Apache-2.0 (usage-lib's NOTICE says so for
  # kdl, heck, and shell-words) holds that license's text only here, and a
  # binary distribution of that code must carry it. Folders of tests,
  # benchmarks, and examples are not linked, so their files are left out, as
  # are hidden ones.
  private def extra_license_files(dir, notices)
    found = Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).select do |path|
      parts = path.split("/")
      parts.size > 1 && File.file?(File.join(dir, path)) && parts.none? { |part| part.start_with?(".") } &&
        parts[0..-2].none? { |part| UNLINKED_FOLDERS.include?(part) } && parts.last.match?(NOTICE_FILES) &&
        !File.extname(path).match?(SOURCE_EXTENSIONS)
    end
    named = notices.flat_map do |name|
      File.read(File.join(dir, name), encoding: "UTF-8").scrub.scan(%r{[\w.][\w./-]*}).select do |token|
        token.include?("/") && File.file?(File.join(dir, token)) && !token.start_with?("../")
      end
    end
    (found + named).uniq.sort
  end

  # An SPDX expression as the terms all of which apply, each the licenses
  # any one of which will do. Cargo's old "MIT/Apache-2.0" is an OR.
  private def license_terms(expression)
    expression.split(/\s+AND\s+/).map do |term|
      term.delete("()").split(%r{\s+OR\s+|/}).map(&:strip).reject(&:empty?)
    end.reject(&:empty?)
  end

  # The text of +license+ in +package+: its license_file, or a LICENSE file
  # beside its manifest. A file named for the license's short name, the
  # identifier up to its first hyphen in capitals, is the one Rust's API
  # guidelines name for each text of a dual-licensed crate (C-PERMISSIVE):
  # LICENSE-APACHE for Apache-2.0 and LICENSE-MIT for MIT. +nil+ where the
  # package has none of them.
  private def license_text(package, license)
    dir = File.dirname(package["manifest_path"])
    short = "LICENSE-#{license.split('-').first.upcase}"
    candidates = [
      package["license_file"],
      "LICENSE-#{license}",
      "LICENSE-#{license}.txt",
      short,
      "#{short}.txt",
      "LICENSE",
      "LICENSE.txt",
      "LICENSE.md",
      # The Unlicense's text is in a file of its own name.
      ("UNLICENSE" if license == "Unlicense"),
    ].compact
    path = candidates.map { |name| File.expand_path(name, dir) }.find { |file| File.file?(file) }
    File.read(path, encoding: "UTF-8") if path
  end
end
