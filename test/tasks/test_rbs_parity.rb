# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../tasks/desktop"
require_relative "../../tasks/rbs_parity"

# A class defined outside the fixture library, which the library reopens.
class RbsParityReopened
end

# Tests the lint that keeps sig/ and lib/ describing the same methods.
#
# Each test writes a signature for a small fixture library and checks what
# the lint reports, so a rule that stops firing fails here.
class TestRbsParity < Minitest::Test
  LIB = Dir.mktmpdir("rbs_parity_lib")
  File.write(File.join(LIB, "fixture.rb"), <<~RUBY)
    module RbsParityFixture
      module Manager
        def app_handle
          raise NotImplementedError, "implement app_handle"
        end

        def config
          app_handle.config
        end
      end

      class Handle
        include Manager

        def initialize(name)
          @name = name
        end

        def app_handle
          self
        end

        def label
          @name
        end
        alias title label

        def rename(name, suffix = nil, upcase: false)
          @name = [name, suffix].compact.join
        end

        def self.build
          new("x")
        end

        protected def peer
          self
        end

        private def secret
          1
        end
      end

      module Helpers
        module_function

        def shout(text)
          text.upcase
        end
      end

      class Plugin
        def name
          "plugin"
        end
      end

      class Point < Data.define(:x, :y)
      end

      module Leaky
        module Deep
        end
      end

      module Kept
        module Nested
        end
      end
      private_constant :Kept
    end

    class RbsParityReopened
      def added
        1
      end
    end
  RUBY
  load File.join(LIB, "fixture.rb")
  Minitest.after_run { FileUtils.remove_entry(LIB) }

  # Everything the fixture defines, declared faithfully.
  FAITHFUL = <<~RBS
    module RbsParityFixture
      module Manager
        def app_handle: () -> Handle
        def config: () -> String
      end

      class Handle
        include Manager
        def initialize: (String name) -> void
        def app_handle: () -> Handle
        def label: () -> String
        alias title label
        def rename: (String name, ?String? suffix, ?upcase: bool) -> String
        def self.build: () -> Handle
        def peer: () -> Handle

        private

        def secret: () -> Integer
      end

      module Helpers
        def self?.shout: (String text) -> String
      end

      interface _Plugin
        def name: () -> String
      end

      class Plugin
        include _Plugin
      end

      class Point < Data
        attr_reader x: Integer
        attr_reader y: Integer
        def self.new: (Integer x, Integer y) -> Point
                    | (x: Integer, y: Integer) -> Point
      end
    end

    class RbsParityReopened
      def added: () -> Integer
    end
  RBS

  private def violations(rbs, allowed: [], native_namespaces: [])
    Dir.mktmpdir do |sig|
      File.write(File.join(sig, "fixture.rbs"), rbs)
      RbsParity.new(sig_dirs: [sig], lib_dirs: [LIB], native_namespaces:, allowed:).violations
    end
  end

  # Loads +source+ into the fixture library for one test, then removes the
  # file and the constant so later tests do not see it.
  private def with_fixture(constant, source)
    path = File.join(LIB, "extra_#{name}.rb")
    File.write(path, source)
    load path
    yield
  ensure
    File.delete(path)
    RbsParityFixture.__send__(:remove_const, constant) if RbsParityFixture.const_defined?(constant, false)
  end

  def test_a_faithful_signature_passes
    assert_empty violations(FAITHFUL)
  end

  def test_a_declaration_only_an_ancestor_implements_is_flagged
    rbs = FAITHFUL.sub("def label: () -> String", "def label: () -> String\n    def config: () -> String")

    assert_equal [
"RbsParityFixture::Handle#config: declared in sig/ but only inherited from " \
  "RbsParityFixture::Manager; define it here or drop the declaration",
], violations(rbs)
  end

  def test_a_class_inheriting_a_stub_is_flagged_even_without_a_declaration
    with_fixture(:Stubbed, "class RbsParityFixture::Stubbed\n  include RbsParityFixture::Manager\nend\n") do
      rbs = "#{FAITHFUL}\nclass RbsParityFixture::Stubbed\n  include RbsParityFixture::Manager\nend\n"

      assert_equal [
"RbsParityFixture::Stubbed#app_handle: inherited from RbsParityFixture::Manager, whose " \
  "app_handle only raises NotImplementedError; define it here",
], violations(rbs)
    end
  end

  def test_a_declared_method_missing_from_lib_is_flagged
    rbs = FAITHFUL.sub("def label: () -> String", "def label: () -> String\n    def subtitle: () -> String")

    assert_equal ["RbsParityFixture::Handle#subtitle: declared in sig/ but not defined in lib/"], violations(rbs)
  end

  # RBS has no syntax for a refinement, so a module of refinements declares
  # the methods it refines as its own, as Steep reads a refine block.
  def test_a_module_s_refined_methods_count_as_its_own
    source = "module RbsParityFixture::Refined\n  refine Integer do\n    def doubled\n      self * 2\n    end\n  end\nend\n"
    with_fixture(:Refined, source) do
      rbs = "#{FAITHFUL}\nmodule RbsParityFixture::Refined\n  def doubled: () -> Integer\nend\n"

      assert_empty violations(rbs)
      missing = rbs.sub("def doubled: () -> Integer", "def doubled: () -> Integer\n  def tripled: () -> Integer")
      assert_equal ["RbsParityFixture::Refined#tripled: declared in sig/ but not defined in lib/"], violations(missing)
      refute_empty violations(rbs.sub("() -> Integer", "(Integer by) -> Integer"))
    end
  end

  # Refinement modules are anonymous, so a public method one defines is
  # found through the module that holds it, and needs a signature there.
  def test_a_refined_method_without_a_signature_is_flagged
    source = "module RbsParityFixture::RefinedUndeclared\n  refine Integer do\n    def doubled\n      self * 2\n    end\n\n" \
      "    def halved\n      self / 2\n    end\n\n    private def hidden\n      0\n    end\n  end\nend\n"
    with_fixture(:RefinedUndeclared, source) do
      rbs = "#{FAITHFUL}\nmodule RbsParityFixture::RefinedUndeclared\n  def doubled: () -> Integer\nend\n"

      assert_equal [
        "RbsParityFixture::RefinedUndeclared#halved: public in the refinement of Integer in lib/ but has no signature",
      ], violations(rbs)
      assert_empty violations(rbs.sub("def doubled: () -> Integer", "def doubled: () -> Integer\n  def halved: () -> Integer"))
    end
  end

  # RBS cannot say which refinement a module's method belongs to, so a
  # declared method must be in every refinement the module holds, with the
  # visibility and arguments the signature gives.
  def test_a_refined_method_must_be_in_every_refinement
    source = "module RbsParityFixture::RefinedEach\n  refine Integer do\n    def doubled\n      self * 2\n    end\n  end\n\n" \
      "  refine Float do\n    def tripled\n      self * 3\n    end\n  end\n\n" \
      "  refine String do\n    def doubled(times)\n      self * times\n    end\n\n" \
      "    def tripled\n      self * 3\n    end\n  end\nend\n"
    with_fixture(:RefinedEach, source) do
      rbs = "#{FAITHFUL}\nmodule RbsParityFixture::RefinedEach\n  def doubled: () -> Integer\n  def tripled: () -> Integer\nend\n"

      assert_equal [
        "RbsParityFixture::RefinedEach#doubled: declared in sig/ but not defined in the refinement of Float in lib/",
        "RbsParityFixture::RefinedEach#doubled: overload () passes arguments the implementation does not accept",
        "RbsParityFixture::RefinedEach#tripled: declared in sig/ but not defined in the refinement of Integer in lib/",
      ], violations(rbs)
    end
  end

  # A module that refines a class and its singleton class, as one Rust
  # trait impl gives a Ruby class both class and instance methods, holds
  # each method in the refinements of one kind, and needs it in each
  # refinement of that kind.
  def test_a_refined_method_must_be_in_every_refinement_of_its_kind
    source = "module RbsParityFixture::RefinedKinds\n  refine String.singleton_class do\n    def made\n      new\n    end\n  end\n\n" \
      "  refine Symbol.singleton_class do\n    def made\n      :made\n    end\n  end\n\n" \
      "  refine String do\n    def doubled\n      self * 2\n    end\n  end\n\n" \
      "  refine Symbol do\n    def doubled\n      self\n    end\n\n    def tripled\n      self\n    end\n  end\nend\n"
    with_fixture(:RefinedKinds, source) do
      rbs = "#{FAITHFUL}\nmodule RbsParityFixture::RefinedKinds\n  def made: () -> untyped\n  def doubled: () -> untyped\nend\n"

      assert_equal [
        "RbsParityFixture::RefinedKinds#tripled: public in the refinement of Symbol in lib/ but has no signature",
      ], violations(rbs)
      assert_equal [
        "RbsParityFixture::RefinedKinds#tripled: declared in sig/ but not defined in the refinement of String in lib/",
      ], violations(rbs.sub("def doubled: () -> untyped", "def doubled: () -> untyped\n  def tripled: () -> untyped"))
    end
  end

  def test_a_private_refined_method_declared_public_is_flagged
    source = "module RbsParityFixture::RefinedPrivately\n  refine Integer do\n    private def doubled\n      self * 2\n    end\n  end\nend\n"
    with_fixture(:RefinedPrivately, source) do
      rbs = "#{FAITHFUL}\nmodule RbsParityFixture::RefinedPrivately\n  def doubled: () -> Integer\nend\n"

      assert_equal [
        "RbsParityFixture::RefinedPrivately#doubled: public in sig/ but private in the refinement of Integer in lib/",
      ], violations(rbs)
    end
  end

  def test_a_declared_class_missing_from_lib_is_flagged
    rbs = "#{FAITHFUL}\nclass RbsParityGhost\nend\n"

    assert_equal ["RbsParityGhost: declared in sig/ but not defined in lib/"], violations(rbs)
  end

  # Another platform's signatures describe code that does not load here.
  def test_an_excluded_signature_file_is_not_read
    Dir.mktmpdir do |sig|
      File.write(File.join(sig, "fixture.rbs"), FAITHFUL)
      File.write(File.join(sig, "other_platform.rbs"), "class RbsParityGhost\nend\n")
      parity = -> (excluded) { RbsParity.new(sig_dirs: [sig], lib_dirs: [LIB], excluded_sigs: excluded).violations }

      assert_equal ["RbsParityGhost: declared in sig/ but not defined in lib/"], parity.call([])
      assert_empty parity.call([File.join(sig, "other_platform.rbs")])
    end
  end

  def test_a_public_method_without_a_signature_is_flagged
    rbs = FAITHFUL.sub("    def label: () -> String\n", "")

    assert_equal ["RbsParityFixture::Handle#label: public in lib/ but has no signature"], violations(rbs)
  end

  def test_a_singleton_method_without_a_signature_is_flagged
    rbs = FAITHFUL.sub("    def self.build: () -> Handle\n", "")

    assert_equal ["RbsParityFixture::Handle.build: public in lib/ but has no signature"], violations(rbs)
  end

  def test_an_alias_needs_a_signature
    rbs = FAITHFUL.sub("    alias title label\n", "")

    assert_equal ["RbsParityFixture::Handle#title: public in lib/ but has no signature"], violations(rbs)
  end

  def test_a_declared_alias_must_exist
    rbs = FAITHFUL.sub("    alias title label\n", "    alias title label\n    alias heading label\n")

    assert_equal ["RbsParityFixture::Handle#heading: declared in sig/ but not defined in lib/"], violations(rbs)
  end

  def test_visibility_must_match
    rbs = FAITHFUL.sub("private\n", "")

    assert_equal ["RbsParityFixture::Handle#secret: public in sig/ but private in lib/"], violations(rbs)
  end

  def test_a_protected_method_may_only_be_declared_public
    rbs = FAITHFUL.sub("    def peer: () -> Handle\n", "    private def peer: () -> Handle\n")

    assert_equal ["RbsParityFixture::Handle#peer: private in sig/ but protected in lib/"], violations(rbs)
  end

  def test_a_private_method_declared_in_lib_need_not_be_signed
    rbs = FAITHFUL.sub("        def secret: () -> Integer\n", "")

    assert_empty violations(rbs)
  end

  def test_a_module_function_is_public_on_the_module_and_private_on_includers
    rbs = FAITHFUL.sub("def self?.shout:", "def shout:")

    assert_equal [
      "RbsParityFixture::Helpers#shout: public in sig/ but private in lib/",
      "RbsParityFixture::Helpers.shout: public in lib/ but has no signature",
], violations(rbs)
  end

  def test_an_included_interface_declares_its_methods
    rbs = FAITHFUL.sub("    def name: () -> String\n", "")

    assert_equal ["RbsParityFixture::Plugin#name: public in lib/ but has no signature"], violations(rbs)
  end

  def test_an_overload_passing_too_many_arguments_is_flagged
    rbs = FAITHFUL.sub("def label: () -> String", "def label: (Integer width) -> String")

    assert_equal [
"RbsParityFixture::Handle#label: overload (Integer width) passes arguments the implementation " \
  "does not accept",
], violations(rbs)
  end

  def test_an_overload_omitting_a_required_argument_is_flagged
    rbs = FAITHFUL.sub("def rename: (String name, ?String? suffix, ?upcase: bool)", "def rename: (?upcase: bool)")

    assert_equal 1, violations(rbs).grep(/Handle#rename: overload/).size
  end

  def test_an_overload_passing_an_unknown_keyword_is_flagged
    rbs = FAITHFUL.sub("?upcase: bool)", "?upcase: bool, ?trim: bool)")

    assert_equal 1, violations(rbs).grep(/Handle#rename: overload/).size
  end

  def test_initialize_arity_backs_self_new_on_a_plain_class
    rbs = FAITHFUL.sub("def initialize: (String name) -> void", "def initialize: () -> void")

    assert_equal [
"RbsParityFixture::Handle#initialize: overload () passes arguments the implementation " \
  "does not accept",
], violations(rbs)
  end

  def test_data_new_must_take_the_members
    rbs = FAITHFUL.sub("def self.new: (Integer x, Integer y) -> Point", "def self.new: (Integer x) -> Point")

    assert_equal ["RbsParityFixture::Point.new: overload (Integer x) does not match the Data members (x, y)"],
      violations(rbs)
  end

  def test_data_readers_must_be_declared
    rbs = FAITHFUL.sub("    attr_reader y: Integer\n", "")

    assert_equal ["RbsParityFixture::Point#y: public in lib/ but has no signature"], violations(rbs)
  end

  def test_initialize_on_a_data_class_is_flagged_even_beside_self_new
    rbs = FAITHFUL.sub("    attr_reader y: Integer\n", "    attr_reader y: Integer\n    def initialize: (x: Integer, y: Integer) -> void\n")

    assert_equal [
"RbsParityFixture::Point#initialize: declared on a Data class; declare self.new instead",
], violations(rbs)
  end

  def test_new_on_a_module_is_flagged
    rbs = FAITHFUL.sub("module Manager\n", "module Manager\n    def self.new: () -> Manager\n")

    assert_equal ["RbsParityFixture::Manager.new: declared in sig/ but not defined in lib/"], violations(rbs)
  end

  def test_new_on_a_plain_class_without_initialize_is_flagged
    with_fixture(:Bare, "class RbsParityFixture::Bare\nend\n") do
      rbs = "#{FAITHFUL}\nclass RbsParityFixture::Bare\n  def self.new: () -> RbsParityFixture::Bare\nend\n"

      assert_equal ["RbsParityFixture::Bare.new: declared in sig/ but neither new nor initialize is defined in lib/"],
        violations(rbs)
    end
  end

  def test_a_reopened_class_is_checked
    rbs = FAITHFUL.sub("  def added: () -> Integer\n", "")

    assert_equal ["RbsParityReopened#added: public in lib/ but has no signature"], violations(rbs)
  end

  # Comparable stands in for a native module: its constant has no Ruby
  # source location, so only a native namespace makes it ours.
  def test_a_native_namespace_makes_source_less_modules_ours
    assert_empty violations(FAITHFUL).grep(/\AComparable#/)
    assert_includes violations(FAITHFUL, native_namespaces: ["Comparable"]),
      "Comparable#between?: public in lib/ but has no signature"
  end

  def test_an_allowed_key_is_not_reported
    rbs = FAITHFUL.sub("    def label: () -> String\n", "")

    assert_empty violations(rbs, allowed: ["RbsParityFixture::Handle#label"])
  end

  # The sig/ files of one gem, by path under sig/, as the lint reads them,
  # beside the public file that declares the namespace, as a gem has.
  private def internal_violations(files)
    Dir.mktmpdir do |sig|
      { "namespace.rbs" => "module RbsParityFixture\nend\n" }.merge(files).each do |path, rbs|
        FileUtils.mkdir_p(File.dirname(File.join(sig, path)))
        File.write(File.join(sig, path), rbs)
      end
      lines = RbsParity.new(sig_dirs: [sig], lib_dirs: [LIB]).violations.grep(/which holds what Ruby keeps private/)
      lines.map { |line| line.gsub(Pathname(sig).relative_path_from(Dir.pwd).to_s, "sig") }
    end
  end

  PRIVATE_KEPT = <<~RBS
    module RbsParityFixture
      module Kept
        module Nested
        end
      end
    end
  RBS

  def test_a_public_module_declared_in_an_internal_file_is_flagged
    rbs = "module RbsParityFixture\n  module Leaky\n  end\nend\n"

    assert_equal [
      "RbsParityFixture::Leaky: declared in sig/ferro/internal.rbs, which holds what Ruby keeps private, " \
        "but Ruby exposes it as a public constant of RbsParityFixture; " \
        "add private_constant :Leaky to RbsParityFixture, or declare it in a file of the public API",
    ], internal_violations("ferro/internal.rbs" => rbs)
  end

  def test_a_native_file_and_a_platform_part_of_either_count
    rbs = "module RbsParityFixture\n  module Leaky\n  end\nend\n"

    %w[ferro/native.rbs ferro/native_linux.rbs ferro/internal_linux.rbs].each do |path|
      assert_match(%r{\ARbsParityFixture::Leaky: declared in sig/#{path},}, internal_violations(path => rbs).first)
    end
  end

  def test_a_private_constant_passes_and_so_does_what_it_holds
    assert_empty internal_violations("ferro/internal.rbs" => PRIVATE_KEPT)
  end

  def test_a_public_module_declared_in_a_public_file_is_not_checked
    rbs = "module RbsParityFixture\n  module Leaky\n  end\nend\n"

    assert_empty internal_violations("ferro.rbs" => rbs)
  end

  # A class that an internal file reopens to declare a constant of its own,
  # as ferro-url's ParseError does, is a public class that a public file
  # declares.
  def test_a_class_a_public_file_declares_may_be_reopened_in_an_internal_file
    rbs = "module RbsParityFixture\n  module Leaky\n  end\nend\n"

    assert_empty internal_violations("ferro.rbs" => rbs, "ferro/internal.rbs" => rbs)
  end

  def test_what_an_exposed_module_holds_is_not_reported_again
    rbs = "module RbsParityFixture\n  module Leaky\n    module Deep\n    end\n  end\nend\n"

    assert_equal ["RbsParityFixture::Leaky"], internal_violations("ferro/internal.rbs" => rbs).map { |line| line[/\A[^:]+::\w+/] }
  end

  def test_an_exposed_module_inside_a_private_one_is_not_flagged_and_one_beside_it_is
    rbs = "#{PRIVATE_KEPT}module RbsParityFixture\n  module Leaky\n  end\nend\n"

    assert_equal ["RbsParityFixture::Leaky"], internal_violations("ferro/native.rbs" => rbs).map { |line| line[/\A[^:]+::\w+/] }
  end

  def test_an_allowed_exposed_module_is_not_reported
    rbs = "module RbsParityFixture\n  module Leaky\n  end\nend\n"
    Dir.mktmpdir do |sig|
      FileUtils.mkdir_p(File.join(sig, "ferro"))
      File.write(File.join(sig, "ferro/internal.rbs"), rbs)
      File.write(File.join(sig, "namespace.rbs"), "module RbsParityFixture\nend\n")

      found = RbsParity.new(sig_dirs: [sig], lib_dirs: [LIB], allowed: ["RbsParityFixture::Leaky"]).violations
      assert_empty found.grep(/which holds what Ruby keeps private/)
    end
  end

  # The script loads every file of a gem, and one of ferro-notify_rust's
  # asks the notification server for its version as Ruby loads it, so on a
  # CI runner D-Bus waited 120 s for a server that can't start there.
  def test_the_script_loads_a_gem_s_files_with_no_session_bus
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "asks.rb"), 'warn "bus: #{ENV.fetch(\'DBUS_SESSION_BUS_ADDRESS\')}"')

      output, status = Open3.capture2e({ "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/session/bus" }, RbConfig.ruby,
        File.expand_path("../../tasks/rbs_parity.rb", __dir__), "--lib", dir)

      assert_predicate status, :success?, output
      assert_includes output, "bus: #{Desktop::NO_BUS.fetch('DBUS_SESSION_BUS_ADDRESS')}\n"
    end
  end
end
