# frozen_string_literal: true

require "prism"
require "yaml"

# The other Ferro gems that a packaged gem uses, which the packaging checks
# hold against those its gemspec declares
# (docs/contributors/design/repository.md, "A gem that depends on another
# gem"). A gem uses each gem whose feature its lib/ requires, whose module
# its lib/ names as <tt>Ferro::Url</tt>, or whose release its needs.yml
# lists for its build.
class GemUses
  # [gems] Every gem; each has a +name+ and a +native_namespace+, the module
  #   it defines.
  def initialize(gems)
    @namespaces = gems.to_h { |gem| [gem.native_namespace, gem.name] }
  end

  # Each gem that the package unpacked in +dir+ uses, but +name+, itself:
  # by its name, the first file of the package that uses it.
  def of(dir, name)
    uses = {}
    Dir.glob("ext/*/needs.yml", base: dir).sort.each do |file|
      YAML.safe_load_file(File.join(dir, file)).each_key { |used| uses[used] ||= file }
    end
    Dir.glob("lib/**/*.rb", base: dir).sort.each do |file|
      each_use(Prism.parse_file(File.join(dir, file)).value) { |used| uses[used] ||= file }
    end
    uses.except(name)
  end

  # Yields the name of the gem that +node+, or a node in it, uses, once for
  # each use.
  private def each_use(node, &)
    used = required(node) || named(node)
    yield used if used
    node.compact_child_nodes.each { |child| each_use(child, &) }
  end

  # The gem whose feature +node+ requires, such as ferro-url for
  # <tt>require "ferro/url"</tt>, or +nil+.
  private def required(node)
    return unless node.is_a?(Prism::CallNode) && node.name == :require && !node.receiver

    feature = node.arguments&.arguments&.first
    short = feature.unescaped[%r{\Aferro/(\w+)}, 1] if feature.is_a?(Prism::StringNode)
    "ferro-#{short}" if short
  end

  # The gem whose module +node+ names, or +nil+.
  private def named(node)
    @namespaces[node.slice.delete_prefix("::")] if node.is_a?(Prism::ConstantPathNode)
  end
end
