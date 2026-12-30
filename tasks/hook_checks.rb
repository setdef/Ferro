# frozen_string_literal: true

require_relative "impact"

# The checks the pre-push hook runs for a push: those nearest what it
# changes, so that the hook takes about a minute for every kind of change
# (docs/contributors/design/gate.md, "What the hook leaves to CI"). CI
# runs every check the change can affect after the push (Impact.since), so
# a check left out here still runs there.
#
# Every push runs the repository's checks, Impact::WHOLE, but for the
# repository's tests, which write a Makefile for each option set, and with the
# license check cut to the files the push changes (IN_ITS_PLACE). One gem whose
# folder the push changes, the one with the most changed files, gets its own
# checks, its strict compile, its tests that leave the desktop alone, and its
# signature, document, and Rust checks, RDoc coverage among them, but not the
# checks of the gems that need it. A gem's desktop tests, its packaging
# check, and each of its option sets run only when the push changes a file of
# the gem that the check reads and the others don't. A change to the tooling, to what every gem builds
# with, or to what Impact can't sort gets the repository's checks alone,
# whatever Impact chooses for CI.
class HookChecks
  # The files of a gem, relative to its folder, that its packaging check
  # reads and its other checks don't: what says what the package holds,
  # and the license texts it carries.
  PACKAGING = [%r{\A[^/]+\.gemspec\z}, %r{\ALICENSES/}, %r{\ALICENSE[^/]*\z}].freeze

  # The folder of a gem's desktop tests, relative to its folder.
  DESKTOP = %r{\Atest/desktop/}

  # What the hook runs in place of a check that CI runs over the whole
  # repository: nothing for the repository's tests, RDoc coverage for the gem
  # it checks, and the license check for the files the push changes
  # (docs/contributors/design/gate.md, "What the hook leaves to CI").
  IN_ITS_PLACE = {
    "test:repository" => nil,
    "rdoc:check" => "rdoc:check:%s",
    "reuse:lint" => "reuse:changed",
  }.freeze

  # [impact] The Impact of the push's paths, for the gems it changes, and
  #   for what CI runs.
  # [root] The repository, where the push's files are.
  def initialize(impact, root: Dir.pwd)
    @impact = impact
    @root = root
  end

  # The gem the hook checks, of those whose folders the push changes: the
  # one with the most changed files, and of those the first in the gate's
  # order, or none when the push changes no gem's folder. The hook compiles
  # it, runs its Steep, and runs its tests that leave the desktop alone.
  # One gem at most, so that the hook's work doesn't grow with the number
  # of gems a push changes; CI checks the others.
  def gems
    @gems ||= @impact.changed_gems.each_with_index.min_by { |gem, index| [-own(gem).size, index] }.then { |pair| pair ? [pair.first] : [] }
  end

  # The tasks of Impact::STATIC's checks the hook runs, in the gate's order.
  def static_tasks
    tasks(Impact::CHECKS.slice(*Impact::STATIC))
  end

  # The hook's other tasks, in the gate's order.
  def other_tasks
    tasks(Impact::CHECKS) - static_tasks
  end

  # The option sets the hook checks, as FERRO_OPTIONS names each
  # (<tt>kdl:v1</tt>): each set of a changed gem that changes the code on
  # this system and whose build reads a file the push changes that the
  # default build doesn't.
  def option_sets
    gems.flat_map do |gem|
      default = absent_files(gem, {})
      gem.option_sets_on.map { |set| "#{gem.short_name}:#{set}" }.select do |label|
        (default - absent_files(gem, { "FERRO_OPTIONS" => label })).intersect?(paths)
      end
    end
  end

  # The files the hook's license check reads: each file the push changes that
  # is still there, and for a <tt>.license</tt> file, the file it licenses.
  def license_files
    paths.map { |path| path.delete_suffix(".license") }.uniq.select { |path| File.file?(File.join(@root, path)) }
  end

  # One line that says what the hook runs, and that CI runs the rest.
  def description
    checked = gems.empty? ? "the repository's checks" : "the checks of #{gems.map(&:short_name).join(' and ')} and the repository's"
    changed = (paths.empty? && @impact.full?) ? "since #{@impact.reason}" : "for #{paths.size} file(s) changed"
    "#{checked}, #{changed}; CI #{others}runs every check the push can affect after it"
  end

  private def paths
    @impact.paths
  end

  private def others
    count = @impact.changed_gems.size - gems.size
    count.positive? ? "checks the #{count} other changed gem(s) and " : ""
  end

  private def tasks(checks)
    checks.values.flatten.uniq.filter_map { |name| IN_ITS_PLACE.fetch(name, name) }.flat_map do |name|
      if name.include?("%s") then gems.flat_map { |gem| gem_tasks(name, gem) }
      elsif Impact::TOGETHER.include?(name) then signatures? ? [name] : []
      else [name]
      end
    end.uniq
  end

  # The tasks a gem's check +name+, a name with <tt>%s</tt>, stands for in
  # the hook.
  private def gem_tasks(name, gem)
    names = case name
    when "test:%s" then ["test:core:%s", *("test:desktop:%s" if changed?(gem, DESKTOP))]
    when "package:check:%s" then (PACKAGING.any? { |pattern| changed?(gem, pattern) }) ? [name] : []
    else [name]
    end
    names.map { |each| format(each, gem.short_name) }
  end

  # Whether the push changes a file of +gem+ that +pattern+ matches, and
  # that is still there.
  private def changed?(gem, pattern)
    own(gem).any? { |path| pattern.match?(path) && File.file?(File.join(@root, gem.dir, path)) }
  end

  # The paths the push changes in +gem+'s folder, relative to it.
  private def own(gem)
    paths.filter_map { |path| path.delete_prefix("#{gem.dir}/") if path.start_with?("#{gem.dir}/") }
  end

  # Whether a changed gem's signatures changed, which rbs validate of every
  # gem's signatures together reads.
  private def signatures?
    gems.any? { |gem| own(gem).any? { |path| path.start_with?("sig/") } }
  end

  # The signature and Ruby files that +gem+'s build with +env+ lacks.
  private def absent_files(gem, env)
    gem.absent_sigs(env) + gem.absent_code(env)
  end
end
