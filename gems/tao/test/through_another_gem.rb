# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "dependent_extension"
require DependentExtension.through

# Runs a test class's tests again with each method of ferro-tao's that reaches
# tao running another gem's extension in its place, in the test's process and
# in the children it starts. So what a test shows of ferro-tao it shows of
# every gem that uses tao's library: other threads run while a loop does, an
# exception or a break ends the loop and goes on from it, and a thread is
# refused with the same exception
# (gems/tao/docs/contributors/design.md, "Values in another gem").
#
#   class TestValuesThroughAnotherGem < TestValues
#     include ThroughAnotherGem
#   end
module ThroughAnotherGem
  def setup
    super
    FerroTaoDependent.on = true
  end

  def teardown
    FerroTaoDependent.on = false
    super
  end

  private def in_child(script, env = {})
    super("require #{DependentExtension.through.dump}\nFerroTaoDependent.on = true\n#{script}", env)
  end
end
