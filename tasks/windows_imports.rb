# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# The DLLs a Windows extension imports: the ones its import table lists,
# each of which Windows' loader has to find before the extension loads
# (Microsoft's "PE Format", "The .idata Section"). PlatformGem checks them
# in every Windows gem it builds.
#
# It reads the table itself, rather than run a tool that prints it, since
# the two Windows builds' MSYS2s carry different tools (GNU objdump in
# UCRT64, LLVM's in CLANGARM64), and the tooling's tests read tables on
# Linux and macOS too, where mise.toml pins neither.
class WindowsImports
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

  # The names of the DLLs the PE file at +path+ imports, in the table's
  # order.
  def self.of(path)
    new(File.binread(path), path).dlls
  end

  def initialize(bytes, name)
    @bytes = bytes
    @name = name
  end

  # The names of the DLLs the import table lists, in its order: none when
  # the file has no import table.
  def dlls
    entry = import_table or return []
    names = []
    until u32(entry + 12).zero?
      names << name_at(offset_of(u32(entry + 12)))
      entry += ENTRY
    end
    names
  end

  # The file offset of the import table, or nil when there is none: the
  # second entry of the optional header's data directories, which a file
  # may leave out by listing fewer.
  private def import_table
    raise Failure, "#{@name} is not a PE file" unless @bytes.start_with?("MZ")

    header = u32(0x3C)
    raise Failure, "#{@name} has no PE signature" unless @bytes.byteslice(header, 4) == "PE\0\0"

    optional = header + 24
    directories = optional + ((u16(optional) == PE32_PLUS) ? 112 : 96)
    return if u32(directories - 4) < 2 || u32(directories + 8).zero?

    @sections = (0...u16(header + 6)).map { |index| optional + u16(header + 20) + (index * SECTION) }
    offset_of(u32(directories + 8))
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
    @bytes.byteslice(offset, @bytes.bytesize)[/\A[^\0]*/]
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
