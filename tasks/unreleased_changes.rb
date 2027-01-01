# frozen_string_literal: true

# What a gem's CHANGELOG lists as not released yet, as Cutter reads it
# (https://github.com/setdef/Cutter/blob/v3.4.0/docs/explanation/versions.md).
class UnreleasedChanges
  # [changelog] The CHANGELOG's text.
  def initialize(changelog)
    @section = changelog[/^## \[Unreleased\]\n(.*?)(?=^## |\z)/m, 1].to_s
  end

  # Whether the next release has any.
  def any?
    @section.match?(/^- /)
  end

  # Whether one of them breaks something, so that the next release is a
  # breaking one: an entry with the marker, or any under Removed.
  def breaking?
    @section.match?(/^- \*\*Breaking:\*\*/) || @section.split(/^### /).any? { |group| group.start_with?("Removed\n") && group.match?(/^- /) }
  end
end
