# frozen_string_literal: true

require "etc"
require "fileutils"
require "json"
require "open3"

# Whether each gem's build gives the crates below each library it uses the
# features that library's own gem gives them.
#
# Cargo builds a crate once for every build script and macro of a build, with
# the features any of them asks for, and hashes those features into the names
# of the symbols of each crate above it. So a gem whose build asks for one more
# feature below a library imports names the library doesn't export
# (docs/contributors/design/repository.md, "Features of a build script's
# crates"). The answer comes from +cargo tree+, for each gem, option set, and
# target, which takes longer than a test may on a busy machine, so rake saves
# it before the tooling's tests start (#save), and the test reads it (#of).
#
# === Example
#
#   LibraryBuilds.save(FERRO_GEMS, "tmp/library-builds.json")
#   LibraryBuilds.of(FERRO_GEMS) # => [] where every build agrees
module LibraryBuilds
  # One target of each system Ferro's gems build for.
  TARGETS = %w[x86_64-unknown-linux-gnu aarch64-apple-darwin x86_64-pc-windows-gnullvm].freeze

  # The environment variable that holds the file of the last #save, which the
  # test processes rake starts inherit.
  VARIABLE = "FERRO_LIBRARY_BUILDS"

  # A library's crate, which Ferro names ferro_<gem>_dylib.
  LIBRARY = /\Aferro_(\w+)_dylib\z/

  # What <tt>cargo tree --prefix depth -f '|{p}|{f}'</tt> prints, as a graph.
  # A node is a package and its features, without the folder of a package of
  # the checkout, which differs between builds.
  class Tree
    def initialize(text)
      @children = {}
      stack = []
      text.each_line(chomp: true) do |line|
        depth, package, features = line.split("|", 3)
        next unless features

        node = [package.sub(%r{ \((?:/|[A-Z]:)[^)]*\)}, ""), features.delete_suffix(" (*)")]
        depth = Integer(depth)
        stack[depth] = node
        @children[node] ||= []
        @children[stack[depth - 1]] |= [node] if depth.positive?
      end
    end

    # The names of the gems whose libraries the tree holds.
    def libraries
      @children.keys.filter_map { |package, _| package[/\A[^ ]+/][LIBRARY, 1] }.uniq
    end

    # The library crate of +gem+ and every node below it, each as its package
    # and features joined by <tt>|</tt>, or none where the tree lacks it.
    def below(gem)
      seen = {}
      queue = @children.keys.select { |package, _| package.start_with?("ferro_#{gem}_dylib ") }
      until queue.empty?
        node = queue.shift
        next if seen.key?(node)

        seen[node] = node.join("|")
        queue.concat(@children.fetch(node))
      end
      seen.values
    end
  end

  # What Cargo prints of +gem+'s extension built for +target+ with +options+,
  # as extconf.rb builds it.
  def self.cargo_tree(gem, target, options)
    command = [
      "cargo",
      "tree",
      "--offline",
      "--locked",
      "--manifest-path",
      File.join(gem.dir, gem.crate, "Cargo.toml"),
      "-e",
      "normal,build",
      "--target",
      target,
      "--prefix",
      "depth",
      "-f",
      "|{p}|{f}",
      *options,
]
    output, errors, status = Open3.capture3(*command)
    raise "#{command.join(' ')}: #{errors}" unless status.success?

    output
  end

  # Each difference, as a sentence, between what a build of one of +gems+
  # gives a crate below a library and what the library's gem gives it.
  # +ask+ answers Cargo's tree of a gem's build.
  def self.differences(gems, targets: TARGETS, ask: method(:cargo_tree))
    trees = trees_of(gems, targets, ask)
    by_name = gems.to_h { |gem| [gem.short_name, gem] }
    trees.flat_map do |(gem, target, options), tree|
      (tree.libraries - [gem.short_name]).select { |library| by_name.key?(library) }.flat_map do |library|
        build = "#{[gem.short_name, *options].join(' ')} on #{target}: below ferro_#{library}_dylib"
        theirs = trees.fetch([by_name.fetch(library), target, []]).below(library)
        compare(tree.below(library), theirs, "ferro-#{library}'s build").map { |found| "#{build}, #{found}" }
      end
    end.sort
  end

  # Cargo's tree of each build of +gems+, by gem, target, and options, asked
  # for as many at once as the machine has processors.
  def self.trees_of(gems, targets, ask)
    builds = Queue.new
    gems.product(targets).each do |gem, target|
      [[], *gem.option_sets.values].each { |options| builds << [gem, target, options] }
    end
    builds.close
    Array.new(Etc.nprocessors) do
      Thread.new do
        Thread.current.report_on_exception = false
        found = []
        while (build = builds.pop)
          found << [build, Tree.new(ask.call(*build))]
        end
        found
      end
    end.flat_map(&:value).to_h
  end
  private_class_method :trees_of

  def self.compare(ours, theirs, owner)
    (ours - theirs).map { |node| "#{node}, which #{owner} lacks" } +
      (theirs - ours).map { |node| "no #{node}, which #{owner} has" }
  end
  private_class_method :compare

  # Writes the differences among +gems+ into +file+.
  def self.save(gems, file)
    FileUtils.mkdir_p(File.dirname(file))
    File.binwrite(file, JSON.generate(differences(gems)))
    ENV[VARIABLE] = File.expand_path(file)
  end

  # The differences among +gems+: what #save wrote, or else Cargo's answer
  # now.
  def self.of(gems)
    file = ENV.fetch(VARIABLE, nil)
    return differences(gems) unless file && File.file?(file)

    JSON.parse(File.read(file, encoding: Encoding::UTF_8))
  end
end
