# frozen_string_literal: true

require_relative "ferro_gems"
require_relative "option_set_check"

# The share of the gate that one of CI's gate jobs takes
# (docs/contributors/design/gate.md, "Parts of the gate"): with a part
# INDEX/COUNT, every COUNT-th of the repository's checks, then each gem that
# binds its crate's items, and then each that only holds a library
# (FerroGem#library_only?), from the INDEX-th, dealt as OptionSetCheck.part
# deals option sets, so a gem joins a part by its place in FERRO_GEMS. With
# none, all of them.
class GatePart
  # [text] The part, as INDEX/COUNT with INDEX from 0, or empty for the
  #   whole gate. Anything else raises ArgumentError.
  # [gems] Every gem, in the gate's order.
  def initialize(text, gems:)
    libraries, others = gems.partition(&:library_only?)
    @units = OptionSetCheck.part([:repository, *others, *libraries], text)
    @all = gems
  end

  # The gems the part checks, in the gate's order.
  def gems
    @all & @units
  end

  # Whether the part runs the checks that read the whole repository once.
  def repository?
    @units.include?(:repository)
  end
end

# ruby tasks/gate_part.rb PART NAME... prints, on one line, the short names
# among NAMES of the gems that PART checks, for the steps of a gate job
# that run after the gate, such as the Wayland pass on Linux.
if $PROGRAM_NAME == __FILE__
  part = GatePart.new(ARGV.fetch(0), gems: FERRO_GEMS)
  puts part.gems.map(&:short_name).intersection(ARGV.drop(1)).join(" ")
end
