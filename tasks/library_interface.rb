# frozen_string_literal: true

require "open3"
require_relative "windows_dll"

# What the extensions of other gems build on and run with in one precompiled
# gem that only holds a library (FerroGem#library_only?): the shared
# libraries it carries for each Ruby ABI, with the names each exports, and the
# Rust of the crates that those gems compile against. An extension built on
# one release runs with another whose interface is equal, and is the same
# extension whichever of the two it was built on
# (docs/contributors/design/repository.md, "The version of a gem that only
# holds a library").
#
# Cargo hashes a crate's version, source, features, and profile, and those
# of the crates below it, into the names of its symbols, so a library whose
# crate changed in any of these exports other names. A crate that the gem
# holds as source, such as the patched magnus, can change with none of them
# changed, so its Rust is compared as well.
class LibraryInterface
  # Raised when a library's names can't be read; the message says why.
  class Failure < StandardError; end

  # The names of shared libraries.
  LIBRARY = /\.(?:so|dylib|dll)\z/

  # The folders of a crate whose files are in no build of it.
  UNBUILT = %r{/(?:examples|tests|benches)/}

  # A line of a Rust file that is blank or holds a comment alone.
  NO_CODE = %r{\A\s*(?://.*)?\z}

  # [dir] The folder the precompiled gem is unpacked in.
  # [crates] The folders of the crates that other gems compile against,
  #   relative to the gem (the keys of FerroGem#library_crates).
  def initialize(dir, crates)
    @dir = dir
    @crates = crates
  end

  # What is different in +other+, a later release's interface, as a sentence
  # for each difference: none where extensions built on either run with both.
  # A Ruby ABI that only one of the two holds libraries for is no difference,
  # and neither is a library that only the later one has, since an extension
  # that links it takes its crate by name.
  def differences(other)
    shared = libraries.keys & other.libraries.keys
    found = shared.flat_map { |abi| library_differences(abi, other) }.uniq
    found + crate_differences(other)
  end

  # The names that each shared library exports, by its file name, for each
  # Ruby ABI's folder.
  def libraries
    @libraries ||= Dir.glob("lib/**/*", base: @dir).grep(LIBRARY).sort.group_by { |path| File.basename(File.dirname(path)) }
      .transform_values { |paths| paths.to_h { |path| [File.basename(path), exports(File.join(@dir, path))] } }
  end

  # The lines of code of each Rust file of the crates, by its path in the
  # gem.
  def rust
    @rust ||= @crates.flat_map { |crate| Dir.glob("#{crate}/**/*.rs", base: @dir) }.grep_v(UNBUILT).sort.to_h do |path|
      [path, File.readlines(File.join(@dir, path), encoding: "UTF-8").grep_v(NO_CODE)]
    end
  end

  private def library_differences(abi, other)
    before = libraries.fetch(abi)
    after = other.libraries.fetch(abi)
    gone = (before.keys - after.keys).map { |name| "the gem no longer carries #{name}" }
    changed = (before.keys & after.keys).flat_map do |name|
      [names(name, before[name] - after[name], "no longer exports"), names(name, after[name] - before[name], "exports, and didn't,")].compact
    end
    gone + changed
  end

  private def names(library, different, verb)
    return if different.empty?

    "#{library} #{verb} #{different.size} names, among them #{different.first}"
  end

  private def crate_differences(other)
    (rust.keys | other.rust.keys).reject { |path| rust[path] == other.rust[path] }.map { |path| "the code of #{path} is different" }
  end

  # The names that the shared library at +path+ exports.
  private def exports(path)
    return WindowsDll.read(path).exports if path.end_with?(".dll") || File.binread(path, 2) == "MZ"

    # Without -D, nm reads the table that strip removes from a Linux library.
    arguments = path.end_with?(".dylib") ? %w[-g -U] : %w[-D --defined-only]
    output, errors, status = Open3.capture3("nm", *arguments, path)
    raise Failure, "nm #{arguments.join(' ')} #{path} failed: #{errors}" unless status.success?

    output.lines.filter_map { |line| line.split.last }.sort
  rescue WindowsDll::Failure => e
    raise Failure, e.message
  rescue Errno::ENOENT
    raise Failure, "nm is not on PATH, and it lists what #{path} exports"
  end
end
