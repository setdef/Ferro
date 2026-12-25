# frozen_string_literal: true

# Finds a Rust heap container whose written-out type arguments name a magnus
# type that holds a Ruby object, such as <tt>Vec<RString></tt> or
# <tt>HashMap<String, Value></tt> (docs/contributors/design/gate.md,
# "Ruby objects on the heap").
#
# Ruby's garbage collector finds an object from the Ruby thread's stack and
# registers, from the roots it was told of, and from what a marked object
# holds. A heap block that a Rust container allocates is none of these, so
# the collector can free an object that block holds, and the next use reads
# freed memory. magnus's README says so under "Safety": Ruby objects stay on
# the stack, never in a +Vec+, +HashMap+, or +Box+, and nothing in Rust's
# type system enforces it. ADR 009 lists the rule among its consequences.
#
# Clippy's disallowed-types and disallowed-methods (each crate's clippy.toml)
# refuse magnus's +BoxValue+ by the item it resolves to, so this leaves it
# out: +BoxValue+ keeps its object alive from the heap by registering the
# object's address with the collector (<tt>BoxValue::new</tt> in magnus),
# so a +Vec+ of them frees nothing early, and Clippy refuses the type for
# the reason that gate.md gives. Clippy has no rule for a type argument of a
# container, so this reads the source, with these limits, each a place a
# Ruby object can reach the heap that this does not see:
#
# * A container whose type is inferred: <tt>let mut found = Vec::new();
#   found.push(value)</tt>, <tt>collect::<Vec<_>>()</tt>, and +vec![value]+
#   write no argument that names a magnus type.
# * A type that the gem defines and that holds a Ruby object, such as a
#   struct with an +RString+ field, inside a container, and a magnus type
#   that a +type+ alias or a +pub use+ of the gem's gives another path.
# * A generic argument bounded by a trait, as in <tt>Vec<T> where T:
#   ReprValue</tt>.
# * A closure's captures, as in <tt>Box<dyn Fn()></tt>, and a container's
#   type that comes from a macro's expansion.
# * A +Cell+, +RefCell+, +Mutex+, +OnceLock+, or +thread_local!+ that holds a
#   Ruby object where the stack does not reach, which are no heap
#   containers.
#
# It also flags what is safe, which it cannot tell apart: a container in a
# type whose mark function (+DataTypeFunctions::mark+) tells the collector of
# every object in it, and a +Fn(Value)+ in a boxed closure's signature, which
# names +Value+ and holds none.
#
# === Example
#
#   types = RubyObjectsOnHeap.types("gems/kdl/vendor/magnus_kdl/src")
#   RubyObjectsOnHeap.violations("lib.rs", "fn f(v: Vec<RString>) {}", types)
#   # => ["lib.rs:1: Vec<RString> holds RString"]
module RubyObjectsOnHeap
  # The std containers that allocate on the heap, which the check looks
  # inside. +Cow+ owns a +Vec+ or a +String+ once it is written to.
  CONTAINERS = %w[Vec VecDeque Box HashMap BTreeMap HashSet BTreeSet BinaryHeap LinkedList Rc Arc Cow].freeze

  # The magnus types that implement +ReprValue+ and hold no heap object:
  # Ruby tags each of them into the VALUE itself (+Qnil+, +Qtrue+, +Qfalse+,
  # a +Fixnum+, a +Flonum+, a +StaticSymbol+), so no collector ever frees
  # what they hold.
  IMMEDIATES = %w[Qnil Qtrue Qfalse Fixnum Flonum StaticSymbol].freeze

  # The magnus types that hold a Ruby object and do not implement
  # +ReprValue+. +Opaque+ and +OpaqueError+ make a Ruby object +Send+ and
  # +Sync+ and protect nothing; +TypedArray+ holds an +RArray+, +Frame+ holds
  # a +Value+, and +Error+ holds the exception that a Ruby call raised.
  # +BoxValue+ is left to Clippy.
  HOLDERS = %w[Opaque OpaqueError TypedArray Frame Error].freeze

  # The words of a +use+ declaration's tree.
  USE_TOKEN = /::|[{},*]|[A-Za-z_]\w*/

  # A +use+ declaration, up to its semicolon.
  USE = /\buse\s+([^;]+);/m

  # A heap container written with an argument list: +Vec<+, <tt>Vec::<</tt>,
  # or <tt>std::collections::HashMap<</tt>.
  CONTAINER = /(?<![\w:])(?:(?:std|alloc|core)::(?:\w+::)*)?(#{CONTAINERS.join('|')})\s*(?:::\s*)?</

  # What is no code: a line comment, a block comment (they nest in Rust), a
  # raw string, a string, and a character literal, whose quote a lifetime
  # never closes.
  LITERAL = %r{
    //[^\n]*
    | (?<block>/\*(?:[^/*]|/(?!\*)|\*(?!/)|\g<block>)*\*/)
    | (?<!\w)b?r(?<hashes>\#*)".*?"\k<hashes>
    | (?<!\w)b?"(?:\\.|[^"\\])*"
    | (?<!\w)b?'(?:\\.[^']*|[^\\'])'
  }mx

  # A type's path inside an argument list.
  PATH = /(?:::)?[A-Za-z_]\w*(?:\s*::\s*[A-Za-z_]\w*)*/

  # The magnus types that hold a Ruby object, from the magnus source in
  # +source+ (a gem's magnus_source): every type that
  # implements +ReprValue+ (a Ruby value that is no immediate) and HOLDERS.
  # Raises when the source lacks a HOLDER, so a magnus that renames one is
  # noticed instead of leaving it unchecked.
  def self.types(source)
    files = Dir.glob("**/*.rs", base: source).sort.map { |file| File.read(File.join(source, file)) }
    code = files.join("\n")
    repr = code.scan(/^\s*impl(?:<[^>]*>)?\s+ReprValue\s+for\s+(\w+)/).flatten
    missing = HOLDERS.reject { |name| code.match?(/^\s*pub\s+(?:struct|enum)\s+#{name}\b/) }
    raise "#{source} declares no #{missing.join(', ')}" if missing.any? || repr.empty?

    Set.new(repr - IMMEDIATES + HOLDERS)
  end

  # Each place in the Rust +source+ of +path+ where a heap container's
  # written-out arguments name one of +types+, as "path:line: Container<...>
  # holds Type". +types+ names magnus types: a name counts only when the
  # file imports it from magnus or writes its path.
  def self.violations(path, source, types)
    code = code_only(source)
    names, globs = imports(code)
    found = []
    reached = 0
    code.to_enum(:scan, CONTAINER).map { Regexp.last_match }.each do |match|
      next if match.begin(0) < reached

      arguments = arguments_after(code, match.end(0))
      next unless arguments

      held = holding(arguments, types, names, globs)
      next unless held

      reached = match.end(0) + arguments.length
      start = match.begin(0)
      line = code[0, start].count("\n") + 1
      text = code[start..reached].gsub(/\s+/, " ")
      found << "#{path}:#{line}: #{text} holds #{held}"
    end
    found
  end

  # Every violation in the Rust files of +gem+'s extension. A gem whose
  # Cargo.lock locks no magnus, as ferro-rb_sys's, has no magnus type for
  # its Rust to hold, and none to read.
  def self.gem_violations(gem)
    return [] unless takes_magnus?(gem.dir)

    types = types(magnus_source(gem.dir))
    Dir.glob(File.join(gem.dir, "ext", "**", "*.rs")).reject { |file| file.include?("/target/") }
      .flat_map { |file| violations(file, File.read(file), types) }
  end

  # The source of the magnus that Cargo builds the gem in +dir+ with: the
  # folder its Cargo.toml patches magnus to, its own
  # <tt>vendor/magnus_<name></tt>, or <tt>vendor/magnus_magnus</tt>, the
  # copy of ferro-magnus's, for a gem that uses ferro-magnus's library
  # (gems/magnus/docs/contributors/design.md, "magnus's path").
  def self.magnus_source(dir)
    manifest = File.join(dir, "Cargo.toml")
    path = File.read(manifest)[/^\[patch\.crates-io\]\n(?:.*\n)*?magnus = \{ path = "([^"]+)" \}$/, 1]
    raise "#{manifest} patches no magnus" unless path

    File.join(dir, path, "src")
  end

  # Whether the gem in +dir+ locks magnus in its Cargo.lock.
  def self.takes_magnus?(dir)
    File.read(File.join(dir, "Cargo.lock")).include?(%(name = "magnus"\n))
  end

  # +source+ with each comment, string, and character literal emptied and
  # every newline kept, so no text in them is read as code and a line
  # number is still the file's.
  def self.code_only(source)
    source.gsub(LITERAL) { " #{"\n" * Regexp.last_match(0).count("\n")}" }
  end

  # The text between the angle brackets that open just before +offset+, or
  # nil when they never close. A <tt>-></tt> is no bracket.
  def self.arguments_after(code, offset)
    depth = 1
    index = offset
    while index < code.length
      case code[index]
      when "<" then depth += 1
      when ">" then depth -= 1 unless code[index - 1] == "-"
      end
      return code[offset...index] if depth.zero?

      index += 1
    end
    nil
  end
  private_class_method :arguments_after

  # The name of the first of +types+ that +arguments+ writes, or nil. A name
  # is followed to the type it imports, so a type that <tt>use ... as</tt>
  # renames is found by its own name.
  def self.holding(arguments, types, names, globs)
    arguments.scan(PATH).each do |written|
      full = magnus_path(written.delete(" \t\n").split("::").reject(&:empty?), names, globs)
      return full.last if full && types.include?(full.last)
    end
    nil
  end
  private_class_method :holding

  # The path of the magnus type that +segments+ writes, or nil when the
  # type may be another crate's: a path that starts at a name imported from
  # magnus, or at +magnus+ itself, or a bare name that a glob import from
  # magnus brings in. A +prelude+ glob brings in traits only.
  def self.magnus_path(segments, names, globs)
    first, *rest = segments
    full = names.key?(first) ? names[first] + rest : segments
    return full if full.first == "magnus"

    full if segments.one? && !names.key?(first) && globs.any? { |glob| glob.first == "magnus" && glob.last != "prelude" }
  end
  private_class_method :magnus_path

  # The names that +code+'s +use+ declarations bring in, each with the path
  # it stands for, and the paths they import every name of with a glob.
  def self.imports(code)
    names = {}
    globs = []
    code.scan(USE) { |(tree)| parse_use(tree.scan(USE_TOKEN), [], names, globs) }
    [names, globs]
  end
  private_class_method :imports

  # Reads the items of one level of a +use+ tree from +tokens+, under
  # +prefix+, up to the brace that closes the level.
  def self.parse_use(tokens, prefix, names, globs)
    path = prefix.dup
    renamed = nil
    commit = lambda do
      unless path == prefix
        path.pop if path.last == "self"
        names[renamed || path.last] = path.dup
      end
      path = prefix.dup
      renamed = nil
    end
    until tokens.empty?
      case (token = tokens.shift)
      when "::" then next
      when "{" then parse_use(tokens, path, names, globs).then { path = prefix.dup }
      when "}" then return commit.call
      when "," then commit.call
      when "*" then globs << path.dup.tap { path = prefix.dup }
      when "as" then renamed = tokens.shift
      else path << token
      end
    end
    commit.call
  end
  private_class_method :parse_use
end
