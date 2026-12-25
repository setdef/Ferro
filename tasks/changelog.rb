# frozen_string_literal: true

# A gem's CHANGELOG.md, as a release reads it.
#
# Each gem keeps a Keep a Changelog file whose Unreleased section collects
# changes since its last tag. Cutter dates that section and moves the
# links at release time (docs/contributors/design/repository.md,
# "Releasing through Cutter"); this class only reads the file: whether a
# version already has its section, and the entries under Unreleased, as
# Cutter reads them to choose a gem's next version (Cutter's
# docs/explanation/versions.md, "What Cutter reads").
class Changelog
  # The Unreleased link at the bottom of the file, which names the GitHub
  # repository. Cutter moves it when it records a release, so a gem
  # without one cannot be released.
  UNRELEASED_LINK = %r{^\[Unreleased\]: (https://github\.com/[^/\s]+/[^/\s]+)/\S*$}

  # One entry under Unreleased: the <tt>###</tt> heading it is under, such
  # as +Added+, and its text, the list item's lines without its marker.
  Entry = Data.define(:heading, :text) do
    # Whether Cutter counts the entry as breaking: one under Removed, or one
    # whose text starts with the marker <tt>**Breaking:**</tt>.
    def breaking?
      heading == "Removed" || text.start_with?("**Breaking:**")
    end
  end

  # The CHANGELOG.md at +path+.
  def self.read(path)
    new(File.read(path))
  end

  # [text] The file's text, from the working tree or from a commit.
  def initialize(text)
    @text = text
  end

  # Whether the file has a section for +version+.
  def released?(version)
    @text.match?(/^## \[#{Regexp.escape(version.to_s)}\]/)
  end

  # The entries under Unreleased, in the file's order, or none when the file
  # has no Unreleased section.
  def unreleased_entries
    lines = @text.lines(chomp: true)
    start = lines.index { |line| line.start_with?("## [Unreleased]") } or return []
    reader = EntryReader.new
    lines.drop(start + 1).each { |line| break unless reader.read(line) }
    reader.entries
  end

  # Reads the lines after <tt>## [Unreleased]</tt> into entries, one line at
  # a time: a list item at the start of a line, with the lines Markdown
  # counts as part of it, under the last <tt>###</tt> heading. It skips
  # every line of an HTML comment and of a fenced code block, and the
  # section ends at the next heading of level 1 or 2.
  class EntryReader
    # A list item's first line, capturing its text.
    ITEM = /\A(?:[-*+]|\d+[.)]) +(.*)\z/

    # A heading of level 3, capturing its name.
    HEADING = /\A### +(.+?)\s*\z/

    # The start of a fenced code block, capturing its fence.
    FENCE = /\A {0,3}(`{3,}|~{3,})/

    def initialize
      @entries = []
      @heading = nil
      @lines = nil
      @blank = false
      @skip_until = nil
    end

    # Reads +line+, and answers false at the heading that ends the section.
    def read(line)
      return true if skipped?(line)
      return false if line.match?(/\A\#{1,2} /)

      if (heading = line[HEADING, 1])
        close
        @heading = heading
      elsif (item = line[ITEM, 1])
        close
        @lines = [item]
      else
        continue(line)
      end
      true
    end

    # The entries read so far, the last one included.
    def entries
      close
      @entries
    end

    # Whether +line+ is in a comment or a code block, or opens or closes
    # one.
    private def skipped?(line)
      if @skip_until
        @skip_until = nil if line.match?(@skip_until)
        true
      elsif line.include?("<!--")
        @skip_until = /-->/ unless line.include?("-->")
        true
      elsif (fence = line[FENCE, 1])
        @skip_until = /\A {0,3}#{Regexp.escape(fence)}/
        true
      else
        false
      end
    end

    # Adds +line+ to the entry being read, or ends the entry: after a blank
    # line, only an indented line is still part of it.
    private def continue(line)
      return unless @lines

      if line.strip.empty?
        @blank = true
      elsif @blank && !line.start_with?(" ", "\t")
        close
      else
        @lines << "" if @blank
        @lines << line
        @blank = false
      end
    end

    private def close
      @entries << Entry.new(heading: @heading, text: @lines.join("\n").rstrip) if @lines
      @lines = nil
      @blank = false
    end
  end
  private_constant :EntryReader
end
