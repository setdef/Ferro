# frozen_string_literal: true

# What the tables of a Windows extension, or of another DLL, list: the DLLs
# it imports, each of which Windows' loader has to find before the extension
# loads, and the names it exports for others to import (Microsoft's "PE
# Format", "The .idata Section" and "The .edata Section"). PlatformGem checks
# the imports of every Windows gem it builds, and LibraryInterface reads the
# exports.
#
# It reads the tables itself, rather than run a tool that prints them, since
# the two Windows builds' MSYS2s carry different tools (GNU objdump in
# UCRT64, LLVM's in CLANGARM64).
class WindowsDll
  # Raised for a file that is not a PE file, or whose tables point outside
  # it; the message says which.
  class Failure < StandardError; end

  # The optional header's magic number in a PE32+ file, a 64-bit
  # program's; a PE32 file's is 0x10B.
  PE32_PLUS = 0x20B

  # The size of an import directory entry. The table holds one for each
  # DLL, then one of zeros; the name's address, at offset 12, is zero only
  # in that last one.
  ENTRY = 20

  # The size of a section header.
  SECTION = 40

  # Reads the PE file at +path+.
  def self.read(path)
    new(File.binread(path), path)
  end

  def initialize(bytes, name)
    @bytes = bytes
    @name = name
  end

  # The names of the DLLs the import table lists, in its order: none when
  # the file has no import table.
  def imports
    entry = table(1) or return []
    names = []
    until u32(entry + 12).zero?
      names << name_at(offset_of(u32(entry + 12)))
      entry += ENTRY
    end
    names
  end

  # The names the export table lists, in its order, which is the alphabet's:
  # none when the file has no export table.
  def exports
    table = table(0) or return []
    count = u32(table + 24)
    return [] if count.zero?

    names = offset_of(u32(table + 32))
    Array.new(count) { |index| name_at(offset_of(u32(names + (4 * index)))) }
  end

  # The file offset of the table that the entry at +index+ of the optional
  # header's data directories points to, or nil when there is none: 0 for the
  # exports and 1 for the imports. A file may leave an entry out by listing
  # fewer.
  private def table(index)
    raise Failure, "#{@name} is not a PE file" unless @bytes.start_with?("MZ")

    header = u32(0x3C)
    raise Failure, "#{@name} has no PE signature" unless @bytes.byteslice(header, 4) == "PE\0\0"

    optional = header + 24
    directories = optional + ((u16(optional) == PE32_PLUS) ? 112 : 96)
    return if u32(directories - 4) <= index || u32(directories + (8 * index)).zero?

    @sections = (0...u16(header + 6)).map { |index| optional + u16(header + 20) + (index * SECTION) }
    offset_of(u32(directories + (8 * index)))
  end

  # The file offset of the relative virtual address +rva+: its offset in
  # the section whose memory holds it, from where that section's data
  # starts in the file.
  private def offset_of(rva)
    section = @sections.find do |header|
      start = u32(header + 12)
      rva >= start && rva < start + [u32(header + 8), u32(header + 16)].max
    end
    raise Failure, "#{@name} points at #{format('0x%X', rva)}, which no section holds" unless section

    u32(section + 20) + rva - u32(section + 12)
  end

  private def name_at(offset)
    ending = @bytes.index("\0", offset) or raise Failure, "#{@name} ends before a name in it does"
    @bytes.byteslice(offset, ending - offset)
  end

  private def u16(offset)
    read("v", offset)
  end

  private def u32(offset)
    read("V", offset)
  end

  private def read(format, offset)
    @bytes.unpack1(format, offset:) or raise Failure, "#{@name} ends before its headers do"
  rescue ArgumentError
    raise Failure, "#{@name} ends before its headers do"
  end
end
