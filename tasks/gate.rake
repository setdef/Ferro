# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# The gate for one gem, while you work on it. The full gate (rake with no
# arguments) also covers the tooling, the other gems, licensing, RDoc, and
# the pins every gem must share.
namespace :gate do
  FERRO_GEMS.each do |gem|
    desc "Run every check for #{gem.name} alone, its desktop tests included"
    task gem.short_name => [
      "test:allow_desktop",
      "compile:#{gem.short_name}",
      "test:#{gem.short_name}",
      "rust:#{gem.short_name}",
      "steep:#{gem.short_name}",
      "rbs:parity:#{gem.short_name}",
      "package:check:#{gem.short_name}",
    ] do
      sh "bundle", "exec", "rubocop", gem.dir
    end
  end
end

# The pre-push hook's gate (doc/contributors/design/gate.md, "What a push can affect"): the checks a push can affect, chosen
# by Impact from the files it changes since BASE, the commit it replaces on
# the remote, or the whole gate when Impact cannot rule anything out. The
# checks that read only what git tracks run in a rake of their own,
# lint:static, beside the others, as the tooling's tests do
# (doc/contributors/design/gate.md, "Checks that run beside the others").
namespace :gate do
  desc "Run the gate's checks for what changed since BASE, or every check"
  task :affected, [:base] => "test:allow_desktop" do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    puts "gate:affected: #{impact.description}"
    compiles, others = impact.other_tasks.partition { |name| name.start_with?("compile:strict") }
    beside_the_tooling_tests do
      Rake::Task["lint:static:beside"].invoke(args[:base])
      begin
        compiles.each { |name| Rake::Task[name].invoke(args[:base]) }
        impact.compiled_gems.each { |gem| Rake::Task["compile:assume:#{gem.short_name}"].invoke }
        beside_the_core_tests(impact.tested_gems) { others.each { |name| Rake::Task[name].invoke(args[:base]) } }
      ensure
        Rake::Task["lint:static:wait"].invoke
      end
    end
  end
end

# The gate's checks that read only what git tracks (Impact::STATIC), which
# gate:affected runs in a rake of its own, beside the others. They use no
# desktop, so these tasks are not the gate's and do not allow it.
namespace :lint do
  desc "Run the gate's checks that read only what git tracks, for what changed since BASE, or every one"
  task :static, [:base] do |_, args|
    Impact.between(args[:base], gems: FERRO_GEMS).static_tasks.each { |name| Rake::Task[name].invoke(args[:base]) }
  end

  static = nil
  namespace :static do
    task :beside, [:base] do |_, args|
      static = Beside.new(Rake::Task["lint:static"], log: "tmp/lint-static.log",
        command: [Gem.ruby, "-S", "rake", "lint:static[#{args[:base]}]"]).start
    end

    task :wait do
      static&.wait!
    rescue Beside::Failure => e
      abort "❌ #{e.message}"
    end
  end
end

namespace :test do
  desc "Run the tests rake test runs, for what changed since BASE, or every one"
  task :affected, [:base] do |_, args|
    impact = Impact.between(args[:base], gems: FERRO_GEMS)
    puts "test:affected: #{impact.description}"
    beside_the_tooling_tests do
      beside_the_core_tests(impact.tested_gems) { impact.test_tasks.each { |name| Rake::Task[name].invoke } }
    end
  end
end

# Runs the block with the tests of +gems+ that leave the desktop alone in a
# rake for each gem, beside it, each started once its gem is compiled, and
# waits for them, a failed block too. Each gem's tests run apart from the
# others', so a gem's tests need not wait for every gem before it.
def beside_the_core_tests(gems)
  gems.each { |gem| Rake::Task["test:core:#{gem.short_name}:beside"].invoke }
  yield
ensure
  Rake::Task["test:core:wait"].invoke
end

# Runs the block with the tooling's tests in separate rakes beside it,
# and waits for them, a failed block too, so nothing still runs in a
# checkout the next push would move. Every push runs the tooling's tests,
# which read the tooling, not what the gems build, so they need not wait
# for the compiles and the gems' tests.
def beside_the_tooling_tests
  Rake::Task["test:tooling:beside"].invoke
  yield
ensure
  Rake::Task["test:tooling:wait"].invoke
end
