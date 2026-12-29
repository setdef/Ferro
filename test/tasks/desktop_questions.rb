# frozen_string_literal: true

# What TestDesktopTasks asks the real Rakefile, which it loads once, in a
# process of its own, with sh recording its commands in place of running
# them. It runs each task it asks about without its prerequisites, so nothing
# compiles or runs, and prints the answers as JSON on its last line. It reads
# what the tasks are before it runs any, since running a task alone takes its
# prerequisites away.

require "rake"
require "json"
require "stringio"
require_relative "../tracked"

$commands = []
Rake::FileUtilsExt.define_method(:sh) { |*command, **| $commands << command }
Rake.application.init("rake", [])
Rake.application.load_rakefile

# The tasks of each gem's Ruby tests, by kind, from the files git tracks.
minitest = Tracked.gem_dirs(Dir.pwd).flat_map do |dir|
  gem = File.basename(dir)
  kinds = %w[slow desktop].reject { |kind| Tracked.files(Dir.pwd, "#{dir}/test/#{kind}/**/test_*.rb").empty? }
  ["test:ruby:core:#{gem}", *kinds.map { |kind| "test:ruby:#{kind}:#{gem}" }]
end
desktop, slow = %w[desktop slow].map { |kind| minitest.grep(/\Atest:ruby:#{kind}:/) }

printing = lambda do |&block|
  out = StringIO.new
  $stdout = out
  block.call
  out.string
ensure
  $stdout = STDOUT
end
answers = {}

seen = {}
walk = lambda do |task|
  next if seen[task.name]

  seen[task.name] = true
  task.prerequisite_tasks.each(&walk)
end
walk.call(Rake::Task["test:core"])
answers["core_reaches"] = seen.keys
answers["arboard"] = Rake::Task["test:arboard"].prerequisites.dup
answers["test"] = Rake::Task["test"].prerequisites.dup
answers["each_gem"] = Rake::Task.tasks.map(&:name).grep(/\Atest:[a-z0-9_]+\z/).to_h do |name|
  [name, Rake::Task[name].prerequisites.dup]
end
# The tasks that set FERRO_FAST_TIER before they run: those whose
# prerequisites reach test:fast_tier.
answers["fast"] = Rake::Task.tasks.select do |task|
  reached = {}
  reach = lambda do |each|
    next if reached[each.name]

    reached[each.name] = true
    each.prerequisite_tasks.each(&reach)
  end
  task.prerequisite_tasks.each(&reach)
  reached.key?("test:fast_tier")
end.map(&:name)
answers["first"] = ["default", *Rake::Task.tasks.map(&:name).grep(/\Agate:/)].to_h do |name|
  [name, Rake::Task[name].prerequisites.first]
end
answers["commands"] = minitest.to_h { |name| [name, printing.call { Rake::Task["#{name}:cmd"].invoke }] }

# Runs the task alone with FERRO_DESKTOP set to +desktop+, and answers the
# commands it ran (each the environment, then the command) and what it
# printed.
alone = lambda do |name, value|
  ENV["FERRO_DESKTOP"] = value
  task = Rake::Task[name]
  task.clear_prerequisites
  task.reenable
  $commands.clear
  printed = printing.call { task.invoke }
  [$commands.dup, printed]
end
answers["without"] = desktop.to_h { |name| [name, alone.call(name, nil)] }
answers["with"] = desktop.to_h { |name| [name, alone.call(name, "1")] }
answers["core"] = alone.call("test:ruby:core:arboard", "1")
ENV["FERRO_DESKTOP"] = nil
answers["slow"] = slow.to_h { |name| [name, alone.call(name, nil)] }
ENV["FERRO_FAST_TIER"] = "1"
answers["fast_slow"] = slow.to_h { |name| [name, alone.call(name, nil)] }
ENV["FERRO_FAST_TIER"] = nil

ENV["FERRO_DESKTOP"] = nil
Rake::Task["test:allow_desktop"].invoke
answers["allowed"] = ENV["FERRO_DESKTOP"]
Rake::Task["test:fast_tier"].invoke
answers["fast_tier"] = ENV["FERRO_FAST_TIER"]
answers["root"] = Dir.pwd
print "\n", JSON.generate(answers)
