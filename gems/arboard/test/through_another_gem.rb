# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "dependent_extension"
require DependentExtension.through

# Runs a test class's tests again with each method of ferro-arboard's that
# reaches arboard running another gem's extension in its place, in the test's
# process and in the children it starts. So what a test shows of ferro-arboard
# it shows of every gem that uses arboard's library: other threads run while a
# call waits, an interrupt ends a wait and leaves the contents, threads on
# clipboards of their own never crash the process, and what was copied reaches
# a clipboard manager as the process exits
# (gems/arboard/docs/contributors/design.md, "Values in another gem").
#
#   class TestTextThroughAnotherGem < TestText
#     include ThroughAnotherGem
#   end
module ThroughAnotherGem
  # The routed Clipboard.new stands in front of the guard that test_helper.rb
  # set, so both ways to open a clipboard get one of their own.
  Desktop.guard(Ferro::Arboard::Clipboard.singleton_class, :new, "Clipboard.new opens this session's clipboard")
  Desktop.guard(FerroArboardDependent.singleton_class, :open, "FerroArboardDependent.open opens this session's clipboard")

  # What ClipboardSuite::WaylandWrites does for ferro-arboard's writes.
  module WaylandWrites
    def set_text(*)
      ClipboardSuite::WaylandWrites.dispatching { super(*) }
    end

    def set_html(*)
      ClipboardSuite::WaylandWrites.dispatching { super(*) }
    end

    def set_image(*)
      ClipboardSuite::WaylandWrites.dispatching { super(*) }
    end

    def set_file_list(*)
      ClipboardSuite::WaylandWrites.dispatching { super(*) }
    end
  end

  FerroArboardDependent.singleton_class.prepend(WaylandWrites) if Desktop.allowed? && ClipboardSuite.wayland?

  def setup
    super
    FerroArboardDependent.on = true
  end

  def teardown
    FerroArboardDependent.on = false
    super
  end

  private def child_script(script)
    "require #{DependentExtension.through.dump}\nFerroArboardDependent.on = true\n#{script}"
  end
end
