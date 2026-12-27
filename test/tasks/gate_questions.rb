# frozen_string_literal: true

# What TestGateAffected asks the real Rakefile, which it loads once, in a
# process of its own, since a load takes seconds on Windows. It answers each
# question below, and prints the answers as JSON on its last line. Every
# task but those that choose what else runs then records its name when it
# runs, in place of its prerequisites and its work.
#
# Before the load it records, for each task, every file in tasks/ on the
# stack when the task is defined, enhanced, or cleared, so a task a library
# defines for a file (Minitest's, RDoc's, rb_sys's) counts for that file
# too.

require "rake"
require "json"
require "prism"
tasks_dir = File.join(Dir.pwd, "tasks/")
definers = Hash.new { |hash, name| hash[name] = Set.new }
record = lambda do |name|
  caller_locations.each do |location|
    path = location.absolute_path || location.path
    definers[name] << path.delete_prefix("#{Dir.pwd}/") if path&.start_with?(tasks_dir)
  end
end
Rake::Application.prepend(Module.new do
  define_method(:define_task) { |*args, **options, &block| super(*args, **options, &block).tap { |task| record.call(task.name) } }
end)
Rake::Task.prepend(Module.new do
  %i[enhance clear clear_actions clear_prerequisites].each do |method|
    define_method(method) do |*args, &block|
      record.call(name)
      super(*args, &block)
    end
  end
end)
Rake.application.init("rake", [])
Rake.application.load_rakefile

reached = lambda do |names|
  seen = Set.new
  queue = names.dup
  until queue.empty?
    task = Rake::Task[queue.shift]
    next unless seen.add?(task.name)

    queue.concat(task.prerequisite_tasks.map(&:name))
  end
  seen
end
mine = -> (names, gem) { names.select { |name| (name.split(":") & [gem.short_name, gem.extension_name]).any? }.sort }

answers = {}
answers["default"] = Rake::Task["default"].prerequisites.dup
# Each task a file of Impact::CI_TASK_FILES defines or changes, with
# every file that does, and each task that needs one first.
ci = Rake::Task.tasks.map(&:name).select { |name| definers[name].intersect?(Impact::CI_TASK_FILES) }
answers["ci_tasks"] = ci.to_h { |name| [name, definers[name].to_a] }
answers["need_ci_tasks"] = Rake::Task.tasks.reject { |task| ci.include?(task.name) }
  .select { |task| task.prerequisite_tasks.any? { |each| ci.include?(each.name) } }.map(&:name)
# The files of the tasks the hook's two rakes and the rake beside them
# run, taken before the run below records what each of them invokes.
files_of = lambda do |names|
  reached.call(names).flat_map do |name|
    task = Rake::Task[name]
    actions = task.actions.filter_map { |action| action.source_location&.first&.delete_prefix("#{Dir.pwd}/") }
    [*definers[name], *actions.select { |path| path.start_with?("tasks/") }]
  end.uniq
end
hook = %w[gate:affected test:affected lint:static lint:static:beside lint:static:wait default] +
  Impact::CHECKS.values.flatten.flat_map { |name| name.include?("%s") ? FERRO_GEMS.map { |gem| format(name, gem.short_name) } : [name] } +
  %w[test:tooling:beside test:tooling:wait] + Rake::Task.tasks.map(&:name).grep(/\A(?:options|test:core|compile:assume):/)
answers["hook_files"] = files_of.call(hook)
answers["gems"] = FERRO_GEMS.map(&:short_name)
answers["missing"] = FERRO_GEMS.flat_map do |gem|
  Impact.new(paths: ["#{gem.dir}/x"], gems: FERRO_GEMS).tasks.reject { |name| Rake::Task.task_defined?(name) }
end
# The tasks of each check that a narrowed push runs for every gem: its
# tasks for each gem, RuboCop's on the changed files, and the tasks a
# child rake of one of those runs.
children = { "compile:strict:%s" => "compile:%s", "rdoc:check" => "rdoc:coverage" }
answers["check_files"] = Impact::CHECKS.to_h do |check, templates|
  names = templates.grep(/%s/).flat_map { |name| FERRO_GEMS.map { |gem| format(name, gem.short_name) } }
  names << "rubocop:changed" if check == "rubocop"
  names += children.filter_map { |parent, child| child if templates.include?(parent) }
    .flat_map { |name| name.include?("%s") ? FERRO_GEMS.map { |gem| format(name, gem.short_name) } : [name] }
  [check, files_of.call(names).sort]
end
# The checks that read each exception file at the root: the tasks whose
# actions name the file, found by the block each action runs, then the
# checks that reach one. A task Impact::WHOLE names runs on every push,
# so its check needs no rule of its own.
blocks = Hash.new do |hash, path|
  hash[path] = Prism.parse_file(path).value.then do |tree|
    found = []
    walk = lambda do |node|
      found << node if node.is_a?(Prism::BlockNode)
      node.compact_child_nodes.each(&walk)
    end
    walk.call(tree)
    found
  end
end
readers = Rake::Task.tasks.each_with_object(Hash.new { |hash, file| hash[file] = [] }) do |task, found|
  task.actions.each do |action|
    path, line = action.source_location
    next unless path&.start_with?(Dir.pwd)

    text = blocks[path].select { |block| block.location.start_line == line }.map(&:slice).join
    %w[clippy_exceptions.rb rbs_exceptions.rb].each { |file| found[file] << task.name if text.include?(file) }
  end
end
answers["exception_checks"] = %w[clippy_exceptions.rb rbs_exceptions.rb].to_h do |file|
  checks = Impact::CHECKS.filter_map do |check, templates|
    names = templates.flat_map { |name| name.include?("%s") ? FERRO_GEMS.map { |gem| format(name, gem.short_name) } : [name] }
    check if (reached.call(names) & (readers[file] - Impact::WHOLE)).any?
  end
  [file, checks]
end
# The files of each locked gem the Rakefile loads, by the feature a
# require would name.
answers["rakefile_features"] = Gem.loaded_specs.values.to_h do |spec|
  features = $LOADED_FEATURES.filter_map do |feature|
    dir = spec.full_require_paths.find { |path| feature.start_with?(File.join(path, "")) }
    feature.delete_prefix(File.join(dir, "")).sub(%r{\.[^./]+\z}, "") if dir
  end
  [spec.name, features.sort]
end.reject { |_, features| features.empty? }

answers["gate_reaches"] = FERRO_GEMS.to_h { |gem| [gem.short_name, reached.call(["gate:#{gem.short_name}"]).to_a] }
answers["per_gem_forms"] = FERRO_GEMS.to_h do |gem|
  whole_checks = Impact::CHECKS.values.flatten.grep_v(/%s/).uniq
  [gem.short_name, whole_checks.map { |name| "#{name}:#{gem.short_name}" }.select { |name| Rake::Task.task_defined?(name) }]
end

whole = reached.call(["default"])
answers["unreached"] = FERRO_GEMS.to_h do |gem|
  selection = reached.call(Impact.new(paths: ["#{gem.dir}/x"], gems: FERRO_GEMS).tasks)
  [gem.short_name, mine.call(whole, gem) - mine.call(selection, gem)]
end

# Each gem and the gems it needs, which compile before it.
answers["with_needed"] = FERRO_GEMS.to_h { |gem| [gem.short_name, gem.with_needed.map(&:short_name)] }
# Each gem's tests that leave the desktop alone, which the hook's runs
# start in a rake of their own: what starts that rake, by the gem.
lanes = ObjectSpace.each_object(Beside).select { |beside| beside.command.last&.start_with?("test:core:") }
answers["core_slots"] = [lanes.map { |beside| beside.slots&.object_id }.uniq.size, lanes.first.slots&.size, Beside.slots_for]
answers["core_lanes"] = ObjectSpace.each_object(Beside).filter_map do |beside|
  command = beside.command.drop_while { |word| word != "rake" }.drop(1)
  [command.last.delete_prefix("test:core:"), command] if command.last&.start_with?("test:core:")
end.to_h
# The tooling's shards: what the task that starts them needs first, and
# what starts each, and the Ruby a rake starts a Ruby with.
answers["tooling_shards"] = {
  "ruby" => FileUtils::RUBY,
  "prerequisites" => Rake::Task["test:tooling:beside"].prerequisites.dup,
  "commands" => ObjectSpace.each_object(Beside).map(&:command).select { |command| command.join(" ").include?("TestShard.install") }.uniq,
}
# What the tooling's tests wait for when rake runs them whole, and what
# test:gate_answers saves before they start, with the save stood in for,
# since it would run this script.
answers["tooling_prerequisites"] = Rake::Task["test:tooling"].prerequisites.dup
saved = nil
GateAnswers.define_singleton_method(:save) { |root, file| saved = [root, file] }
Rake::Task["test:gate_answers"].invoke
answers["saved_answers"] = saved
# The tasks with work that compile and compile:<gem> reach for the
# first gem once compile:assume:<gem> has run, and for the last gem,
# which it leaves alone.
first, last = FERRO_GEMS.first, FERRO_GEMS.last
Rake::Task["compile:assume:#{first.short_name}"].invoke
compiling = lambda do |gem|
  reached.call(["compile", "compile:#{gem.short_name}"]).select do |name|
    name.include?(gem.extension_name) && Rake::Task[name].actions.any?
  end.sort
end
answers["assumed"] = compiling.call(first)
answers["unassumed"] = compiling.call(last)

# Each option set's checks beside the gate: the choice it builds, and
# the tasks its rakes run, taken while the tasks that hold the checks
# still have their actions, so the checks are not yet garbage.
answers["option_checks"] = ObjectSpace.each_object(OptionSetCheck).to_h do |check|
  gem = check.gem
  same = gem.absent_sigs(check.env) == gem.absent_sigs({}) && gem.absent_code(check.env) == gem.absent_code({})
  [check.label, { "env" => check.env.slice("FERRO_OPTIONS"), "tasks" => check.tasks, "default_files" => same }]
end
# The test tasks that run or load a file in the tooling's test folder:
# those whose globs find one, or whose load path includes the folder.
tooling_folder = File.join(Dir.pwd, "test")
answers["tooling_folder_tasks"] = ObjectSpace.each_object(Minitest::TestTask).filter_map do |task|
  found = task.test_globs.flat_map { |glob| Dir[glob] }.map { |path| File.expand_path(path) }
  loads = task.libs.map { |lib| File.expand_path(lib) }
  task.name.to_s if loads.include?(tooling_folder) || found.any? { |path| path.start_with?("#{tooling_folder}/") }
end.uniq.sort
# What test:<gem> stands for, before the tasks lose their prerequisites.
answers["test_tasks"] = FERRO_GEMS.to_h { |gem| [gem.short_name, Rake::Task["test:#{gem.short_name}"].prerequisites.dup] }

# What gate:option_sets checks, with the runner that would start each
# set's build stood in for by a record of the labels it was handed.
started = nil
OptionSetCheck.define_singleton_method(:run_all) { |checks, _head, **| started = checks.map(&:label) }
["", "HEAD"].each do |bases|
  started = []
  Rake::Task.tasks.each(&:reenable)
  Rake::Task["gate:option_sets"].invoke(*[bases].reject(&:empty?))
  answers["option_sets[#{bases}]"] = started
end
%w[0/2 1/2].each do |part|
  started = []
  Rake::Task.tasks.each(&:reenable)
  Rake::Task["gate:option_sets"].invoke("", part)
  answers["option_sets[,#{part}]"] = started
end

# The Steep runs that go at once are stood in for by a record of what
# their runner was handed, by the invocation, since the real runs take
# minutes.
steeps = []
SteepOutput.define_singleton_method(:run_all!) { |runs, **| steeps.concat(runs.map { |command, env| [command.join(" "), env] }) }

ran = []
Rake::Task.tasks.each do |task|
  next if %w[gate:affected gate:since gate:option_sets test:affected lint:static].include?(task.name)

  task.clear_prerequisites.clear_actions
  # A task that runs under a shard of the tooling's tests is recorded
  # with it, as test:tooling@0/2.
  task.enhance { ran << [task.name, ENV.fetch("FERRO_TEST_SHARD", nil)].compact.join("@") }
end
# The strict compile gate:affected starts is stood in for by a record of
# the rake it would run, among the tasks.
CargoOutput.define_singleton_method(:run!) { |*command, **| ran << command.drop(1).join(" ") }
# So is the packaging check gate:affected starts, by the gems it would
# check.
PackageCheck.define_singleton_method(:new) do |gems:, **|
  names = gems.map { |gem| gem.name.delete_prefix("ferro-") }
  Object.new.tap { |check| check.define_singleton_method(:fast) { ran << "package check #{names.join(' ')}" } }
end
%w[gate:affected gate:since test:affected lint:static].each do |name|
  [[], ["HEAD"]].each do |args|
    ran.clear
    steeps.clear
    Rake::Task.tasks.each(&:reenable)
    Rake::Task[name].invoke(*args)
    answers["#{name}[#{args.join}]"] = ran.dup
    answers["steeps of #{name}[#{args.join}]"] = steeps.dup
  end
end

# What each of the two parts of gate:since runs when no gem has a base,
# and every task each check names for every gem, which the whole gate
# runs.
%w[0/2 1/2].each do |part|
  ran.clear
  Rake::Task.tasks.each(&:reenable)
  Rake::Task["gate:since"].invoke("", part)
  answers["gate:since[,#{part}]"] = ran.dup
end
answers["every_task"] = Impact::CHECKS.values.flatten.flat_map do |name|
  name.include?("%s") ? FERRO_GEMS.map { |gem| format(name, gem.short_name) } : [name]
end.uniq

# What gate:affected runs for a push that changes one gem's files
# alone, for each gem that offers option sets.
answers["one_gem"] = FERRO_GEMS.reject { |gem| gem.option_sets.empty? }.to_h do |gem|
  Impact.define_singleton_method(:between) { |_base, gems:, **| Impact.new(paths: ["#{gem.dir}/x"], gems:) }
  ran.clear
  Rake::Task.tasks.each(&:reenable)
  Rake::Task["gate:affected"].invoke("base")
  [gem.short_name, ran.dup]
end
# What test:affected runs for a push that changes one gem's code.
first = FERRO_GEMS.first
Impact.define_singleton_method(:between) { |_base, gems:, **| Impact.new(paths: ["#{first.dir}/lib/x"], gems:) }
ran.clear
Rake::Task.tasks.each(&:reenable)
Rake::Task["test:affected"].invoke("base")
answers["one_gem_tests"] = [first.short_name, ran.dup]
# What gate:affected runs for a push that changes a file that only two
# of kdl's option sets build.
Impact.define_singleton_method(:between) { |_base, gems:, **| Impact.new(paths: ["gems/kdl/sig/ferro/kdl/v1.rbs"], gems:) }
ran.clear
Rake::Task.tasks.each(&:reenable)
Rake::Task["gate:affected"].invoke("base")
answers["set_file"] = ran.dup
# What gate:affected runs for a push that changes the code of the gem
# that the most gems need, and of the gem that needs the most, with the
# gems CI then checks.
needed = FERRO_GEMS.max_by { |gem| FERRO_GEMS.count { |each| each.with_needed.include?(gem) } }
needs_most = FERRO_GEMS.max_by { |gem| gem.with_needed.size }
Impact.define_singleton_method(:between) { |_base, gems:, **| Impact.new(paths: ["#{needed.dir}/lib/x", "#{needs_most.dir}/lib/x"], gems:) }
ran.clear
Rake::Task.tasks.each(&:reenable)
Rake::Task["gate:affected"].invoke("base")
answers["needed_gem"] = [[needed, needs_most].map(&:short_name), Impact.between("base", gems: FERRO_GEMS).gems.map(&:short_name), ran.dup]
# What gate:affected runs for a push that changes those two gems' gemspecs.
Impact.define_singleton_method(:between) do |_base, gems:, **|
  Impact.new(paths: [needed, needs_most].map { |gem| "#{gem.dir}/#{gem.name}.gemspec" }, gems:)
end
ran.clear
Rake::Task.tasks.each(&:reenable)
Rake::Task["gate:affected"].invoke("base")
answers["two_gemspecs"] = [[needed, needs_most].map(&:short_name), ran.dup]
# What gate:affected runs for a push that changes the files of the gem
# that needs the most gems alone.
needy = FERRO_GEMS.max_by { |gem| gem.with_needed.size }
Impact.define_singleton_method(:between) { |_base, gems:, **| Impact.new(paths: ["#{needy.dir}/x"], gems:) }
ran.clear
Rake::Task.tasks.each(&:reenable)
Rake::Task["gate:affected"].invoke("base")
answers["needy_gem"] = [needy.short_name, ran.dup]
# What lint:static runs for a push that changes the RBS of the first
# gem and of the last.
pair = [FERRO_GEMS.first, FERRO_GEMS.last]
Impact.define_singleton_method(:between) { |_base, gems:, **| Impact.new(paths: pair.map { |gem| "#{gem.dir}/x" }, gems:) }
ran.clear
steeps.clear
Rake::Task.tasks.each(&:reenable)
Rake::Task["lint:static"].invoke("base")
answers["static_steeps"] = [pair.map(&:short_name), steeps.dup, ran.dup]
answers["platform"] = FerroGem.host_platform
answers["option_platforms"] = FERRO_GEMS.to_h { |gem| [gem.short_name, gem.option_sets.keys.to_h { |set| [set, gem.option_platforms.fetch(set, [])] }] }
answers["root"] = Dir.pwd
print "\n", JSON.generate(answers)
