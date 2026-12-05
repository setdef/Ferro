# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "minitest"

# Fails the test that makes magnus look a wrapped type's class up, once the
# gem is loaded (docs/contributors/design/translation.md, "Ractors").
#
# magnus finds the Ruby class of each type a gem wraps the first time
# Ruby wraps one, by calling <tt>Object.const_get("Ferro::Gem::Type")</tt>
# from C, under a OnceLock. Ractors that wrap their first object at once
# make one the winner and the rest wait in the lock without joining a GC
# barrier that the winner's allocation may start, so the barrier never ends
# and the process hangs (setdef/Ferro#287). So a gem's <tt>Init_</tt> finds
# every such class, and wrapping an object afterwards looks nothing up.
#
# A gem's test helper requires this after the gem and calls #watch. Each
# test then ends in a failure that names the classes looked up in it, so a
# gem whose suite wraps each type once on the main Ractor learns of each
# type its <tt>Init_</tt> leaves out.
module ClassLookups
  # The constants magnus looks up begin with this: the namespace of every gem.
  NAMESPACE = "Ferro::"

  # Records each lookup of a class by its path, which only magnus makes.
  module Recording
    # Looks the constant up, recording a path from the main Ractor, the only
    # one that may keep the record.
    def const_get(name, *)
      ClassLookups.record(self, name) if Ractor.main?
      super
    end
  end

  # Reports the lookups a test made, once it has torn down.
  module Reporting
    # Fails the test if magnus looked up a wrapped type's class during it.
    def after_teardown
      super
      found = ClassLookups.take
      flunk ClassLookups.message(found) unless found.empty?
    end
  end

  @found = []

  class << self
    # Starts recording, and failing each test that looked a class up.
    # Calling it again changes nothing.
    def watch
      return if Module.ancestors.include?(Recording)

      Module.prepend(Recording)
      Minitest::Test.prepend(Reporting)
    end

    # Notes +name+ if it is a class's path looked up on +owner+, as magnus
    # looks it up on Object.
    def record(owner, name)
      @found << name if owner.equal?(Object) && name.is_a?(String) && name.start_with?(NAMESPACE)
    end

    # The paths recorded since the last call, which it forgets.
    def take
      found = @found.dup
      @found.clear
      found
    end

    # What a failing test says about the paths looked up in it.
    def message(paths)
      names = paths.uniq.join(", ")
      "magnus looked up #{names} while the test ran, so Init_ has not resolved it. " \
        "Call `<Type as magnus::TypedData>::class(ruby)` for each wrapped type in " \
        "Init_ (docs/contributors/design/translation.md, \"Ractors\")."
    end
  end
end
