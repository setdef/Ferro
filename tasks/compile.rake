# frozen_string_literal: true

require_relative "ferro_extension_task"

# One extension task per gem. rake-compiler names them after the
# extension (compile:ferro_arboard); compile:<gem> is the short name.
#
# A gem with test hooks gets <tt>--enable-test-hooks</tt> for its extconf.rb,
# so every development and test compile builds them (FerroGem#test_hooks).
# The option set FERRO_OPTIONS chooses for a gem reaches its extconf.rb
# the same way, as an installer's arguments after <tt>--</tt> do, and it
# configures in a folder of its own (FerroGem#build_tmp_dir).
#
# A gem whose crate this platform's Ferro gems don't use has no extension to
# compile here (FerroGem#built_on?), so compiling it compiles the gems it
# needs and writes the library crates its tests build against, and
# compile:assume:<gem> takes those as written.
FERRO_GEMS.each do |gem|
  unless gem.built_on?
    desc "Compile the gems #{gem.name} needs, since it has no extension on this platform"
    task "compile:#{gem.short_name}" => ["crates:#{gem.short_name}", *gem.needs.map { |need| "compile:#{need}" }]
    task("compile:assume:#{gem.short_name}") { Rake::Task["crates:#{gem.short_name}"].clear }
    next
  end

  extension = FerroExtensionTask.new(gem) do |ext|
    ext.lib_dir = gem.extension_dir
    ext.tmp_dir = gem.build_tmp_dir
    ext.config_options += gem.test_hooks_config + gem.chosen_options
  end
  # A compile asks for extconf.rb before the Makefile and the sources, so
  # the crates are in place before extconf.rb or make reads them (Rakefile), and
  # so are the gems it needs, since its extconf.rb may read the record of the
  # features that a needed gem's library was built with, which that gem's
  # compile writes (gems/std/docs/contributors/design.md, "The features a
  # library was built with").
  task extension.extconf => ["crates:#{gem.short_name}", *gem.needs.map { |need| "compile:#{need}" }]

  desc "Compile #{gem.name}'s native extension"
  task "compile:#{gem.short_name}" => "compile:#{gem.extension_name}"
end

require_relative "cargo_output"
require_relative "compile_record"

# Compiles +gems+, and the gems they need, those that don't need each other at
# once, and aborts on any warning, since a compile passes with one.
#
# It takes as compiled each gem that a strict compile has left as this one would
# (CompileRecord). It dates the files that have changed since, and those of the
# fixtures that the gems' tests compile, before a gem copies any of them, since
# Cargo compiles what it finds newer than its output. A block runs once the files
# and the crates that Cargo reads are ready, before the compile.
def compile_strictly(gems)
  kept, changed = CompileRecord.of(gems.flat_map(&:with_needed).uniq).partition(&:current?)
  changed.each(&:date_changes)
  FileUtils.touch(gems.flat_map { |gem| Dir.glob("#{gem.dir}/test/fixtures/**/*.rs") })
  gems.each { |gem| Rake::Task["crates:#{gem.short_name}"].invoke }
  kept.each { |record| Rake::Task["compile:assume:#{record.gem.short_name}"].invoke }
  yield if block_given?
  puts "compile:strict: nothing changed in #{kept.map { |record| record.gem.short_name }.join(' ')} since a strict compile" if kept.any?
  at_once { gems.each { |gem| Rake::Task["compile:#{gem.short_name}"].invoke } }
  warnings = Array.new(FerroExtensionTask::WARNINGS.size) { FerroExtensionTask::WARNINGS.pop }
  abort "❌ The compile warned:\n#{warnings.uniq.map { |line| "  #{line}" }.join("\n")}" if warnings.any?

  changed.each(&:write)
rescue CargoOutput::Failure => e
  abort "❌ #{e.message}"
end

# Runs the block with each task's prerequisites invoked at once, as rake's
# --multitask does.
def at_once
  options = Rake.application.options
  before = options.always_multitask
  options.always_multitask = true
  yield
ensure
  options.always_multitask = before
end

# The gate starts here; later compiles are no-ops.
desc "Compile every gem's extension, failing on any rustc or Cargo warning"
task "compile:strict" do
  compile_strictly(FERRO_GEMS)
end

namespace :compile do
  namespace :strict do
    FERRO_GEMS.each do |gem|
      desc "Compile #{gem.name}'s extension, failing on any rustc or Cargo warning"
      task gem.short_name do
        compile_strictly([gem])
      end
    end
  end
end
