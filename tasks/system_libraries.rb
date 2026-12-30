# frozen_string_literal: true

require "open3"
require "yaml"

# The libraries of the system that a Linux precompiled gem's extensions
# link, as the section of the gem's LICENSE-DEPENDENCIES.md that lists them
# (docs/contributors/design/repository.md, "Precompiled gems"). The gem
# contains none of them: whoever installs it needs the system's copy.
#
# tasks/system_libraries.yml gives each library's name and license. A
# library that the extensions link and the list lacks fails the build, so no
# gem goes out with a library nobody has checked. The text of a version of
# the LGPL is the one that the package of a library under it installs, where
# the build's system is one of RPM packages, as the manylinux image is.
class SystemLibraries
  # Raised when the section cannot be written; the message says why.
  class Failure < StandardError; end

  # The list.
  LIST = File.join(__dir__, "system_libraries.yml")

  # The title each version of the LGPL opens its text with, by the version
  # as an SPDX identifier gives it.
  TITLES = {
    "2.0" => /GNU LIBRARY GENERAL PUBLIC LICENSE\s+Version 2, June 1991/,
    "2.1" => /GNU LESSER GENERAL PUBLIC LICENSE\s+Version 2\.1, February 1999/,
  }.freeze

  # [list] The YAML file that names each library by the name the loader
  #   looks it up by.
  def initialize(list = LIST)
    @list = YAML.safe_load_file(list)
  end

  # The section that lists what +files+, a gem's compiled extensions and the
  # libraries beside them, link, but the names in +carried+, which the gem
  # or a gem it depends on has.
  def section(files, carried)
    # Each name, by the first file that links it.
    linked = files.flat_map { |file| needed(file).map { |name| [name, file] } }.uniq(&:first).to_h.except(*carried)
    unknown = linked.keys - @list.keys
    unless unknown.empty?
      raise Failure, "the extension links #{unknown.sort.join(', ')}, which #{LIST} doesn't list; add each there " \
        "with its license, checked at its source"
    end

    render(linked.sort_by(&:first).group_by { |name, _| @list.fetch(name) }.sort_by { |library, _| library["name"].downcase }.to_h)
  end

  # The names +file+'s dynamic section says it needs.
  private def needed(file)
    run("objdump", "-p", file).scan(/^\s*NEEDED\s+(\S+)/).flatten
  end

  # The section for +libraries+, each with the names and files it is linked
  # by, as pairs.
  private def render(libraries)
    lines = [
      "",
      "## Libraries of the system",
      "",
      "The gem's compiled extensions, and the shared library beside each, link the libraries below. The gem uses " \
        "the system's copy of each and doesn't contain it.",
      "",
    ]
    libraries.each do |library, found|
      lines << "- #{library['name']} (#{found.map(&:first).join(', ')}): #{library['license']}. " \
        "Source: #{library['source']}"
    end
    lines.join("\n") << "\n" << texts(libraries)
  end

  # The text of each version of the LGPL that +libraries+ are under, each
  # once, from the package of the first library that installs it.
  private def texts(libraries)
    versions = libraries.keys.flat_map { |library| library["license"].scan(/LGPL-(\d\.\d)/).flatten }.uniq.sort
    versions.map do |version|
      name, text = license_text(version, libraries)
      "\n## The GNU LGPL, version #{version}\n\nFrom the package of #{name}:\n\n```text\n#{text.strip}\n```\n"
    end.join
  end

  private def license_text(version, libraries)
    title = TITLES.fetch(version) { raise Failure, "no title is known for the LGPL #{version}" }
    libraries.each do |library, found|
      next unless library["license"].include?("LGPL-#{version}")

      found.each do |name, file|
        package_licenses(name, file).each do |path|
          text = File.read(path, encoding: "UTF-8").scrub
          return [library["name"], text] if text.match?(title)
        end
      end
    end
    raise Failure, "no package of a library under the LGPL #{version} installs that license's text"
  end

  # The license files of the RPM package that installs the library +name+
  # that +file+ links.
  private def package_licenses(name, file)
    # ldd shows the loader by its path alone, and each other library as its
    # name, "=>", and the path.
    fields = run("ldd", file).lines.map(&:split).find { |line| File.basename(line.first) == name }
    path = (fields[1] == "=>") ? fields[2] : fields[0] if fields
    raise Failure, "ldd finds no #{name} for #{file}" unless path && File.file?(path)

    package = run("rpm", "-qf", "--queryformat", "%{NAME}", File.realpath(path))
    run("rpm", "-q", "--licensefiles", package).lines(chomp: true).select { |each| File.file?(each) }
  end

  private def run(*command)
    output, errors, status = Open3.capture3(*command)
    raise Failure, "#{command.join(' ')} failed: #{errors}" unless status.success?

    output
  rescue Errno::ENOENT
    raise Failure, "#{command.first} is not on this system: a Linux precompiled gem with system libraries is built " \
      "in the manylinux image (.github/scripts/manylinux-gem.sh)"
  end
end
