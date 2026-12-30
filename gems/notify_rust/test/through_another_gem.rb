# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "dependent_extension"
require DependentExtension.through

# Runs a test class's tests again with each method of ferro-notify_rust's that
# reaches notify-rust running another gem's extension in its place, in the
# test's process and in the children it starts. So what a test shows of
# ferro-notify_rust it shows of every gem that uses notify-rust's library: other
# threads run while a call waits for the person, an interrupt and the process's
# exit end a wait where ferro-notify_rust's reference says they do, a setter
# waits for its turn with a handle, and a call outside an application bundle
# raises rather than ends the process
# (gems/notify_rust/docs/contributors/design.md, "Values in another gem").
#
#   class TestGvlThroughAnotherGem < TestGvl
#     include ThroughAnotherGem
#   end
module ThroughAnotherGem
  def setup
    super
    FerroNotifyRustDependent.on = true
  end

  def teardown
    FerroNotifyRustDependent.on = false
    super
  end

  private def child_script(script)
    "require #{DependentExtension.through.dump}\nFerroNotifyRustDependent.on = true\n#{script}"
  end
end
