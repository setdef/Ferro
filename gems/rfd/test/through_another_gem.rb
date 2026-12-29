# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "dependent_extension"
require DependentExtension.through

# Runs a test class's tests again with each method of ferro-rfd's that reaches
# rfd running another gem's extension in its place, in the test's process and
# in the children it starts. So what a test shows of ferro-rfd it shows of
# every gem that uses rfd's library: other threads run while a dialog is open,
# an interrupt ends a wait and leaves the answer, and a parent or a thread is
# refused with the same exception
# (gems/rfd/docs/contributors/design.md, "Values in another gem").
#
#   class TestFutureThroughAnotherGem < TestFuture
#     include ThroughAnotherGem
#   end
module ThroughAnotherGem
  def setup
    super
    FerroRfdDependent.on = true
  end

  def teardown
    FerroRfdDependent.on = false
    super
  end

  private def in_child(script, env = {})
    super("require #{DependentExtension.through.dump}\nFerroRfdDependent.on = true\n#{script}", env)
  end
end
