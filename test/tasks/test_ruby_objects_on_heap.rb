# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/ferro_gems"
require_relative "../../tasks/ruby_objects_on_heap"

# Tests the check that fails on a heap container whose written-out type
# arguments name a magnus type that holds a Ruby object
# (docs/contributors/design/gate.md, "Ruby objects on the heap"): the types
# it takes from magnus's source, what it flags, what it leaves alone, and
# that every gem's native layer passes today.
class TestRubyObjectsOnHeap < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  TYPES = Set.new(%w[RString RArray Value Opaque Error Time Mutex]).freeze

  def violations(source) = RubyObjectsOnHeap.violations("x.rs", source, TYPES)

  def test_types_are_what_magnus_implements_repr_value_for_and_its_holders
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "a.rs"), <<~RUST)
        pub struct RString(NonZeroValue);
        unsafe impl private::ReprValue for RString {}
        impl ReprValue for RString {}
        unsafe impl<T> private::ReprValue for Obj<T> where T: TypedData {}
        impl<T> ReprValue for Obj<T> where T: TypedData {}
        impl ReprValue for Qnil {}
        impl ReprValue for Fixnum {}
      RUST
      File.write(File.join(dir, "b.rs"), RubyObjectsOnHeap::HOLDERS.map { |name| "pub struct #{name}(Value);\n" }.join)

      types = RubyObjectsOnHeap.types(dir)

      assert_includes types, "RString"
      assert_includes types, "Obj"
      assert_includes types, "Opaque"
      refute_includes types, "BoxValue", "Clippy refuses BoxValue, which registers its object"
      refute_includes types, "Qnil", "an immediate holds no object the collector frees"
      refute_includes types, "Fixnum"
    end
  end

  def test_types_fail_when_magnus_no_longer_declares_a_holder
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "a.rs"), "impl ReprValue for RString {}\n")

      error = assert_raises(RuntimeError) { RubyObjectsOnHeap.types(dir) }

      assert_includes error.message, "Opaque"
    end
  end

  def test_each_heap_container_holding_a_ruby_object_is_flagged
    %w[Vec VecDeque Box HashMap BTreeMap HashSet BTreeSet BinaryHeap LinkedList Rc Arc Cow].each do |container|
      source = "use magnus::RString;\nfn f() -> #{container}<RString> {}\n"

      assert_equal ["x.rs:2: #{container}<RString> holds RString"], violations(source), container
    end
  end

  def test_a_container_is_flagged_where_it_is_written
    source = <<~RUST
      use magnus::{RArray, RString, Value, value::Opaque};
      struct Held { names: Vec<RString> }
      fn f(map: std::collections::HashMap<String, Value>) {
          let one = Vec::<RArray>::new();
          let two: Box<
              Opaque<RString>,
          > = todo!();
      }
    RUST

    assert_equal [
      "x.rs:2: Vec<RString> holds RString",
      "x.rs:3: std::collections::HashMap<String, Value> holds Value",
      "x.rs:4: Vec::<RArray> holds RArray",
      "x.rs:5: Box< Opaque<RString>, > holds Opaque",
    ], violations(source)
  end

  def test_a_nested_container_is_flagged_once
    source = "use magnus::Value;\nfn f(x: Vec<(String, Option<Vec<Value>>)>) {}\n"

    assert_equal ["x.rs:2: Vec<(String, Option<Vec<Value>>)> holds Value"], violations(source)
  end

  def test_a_magnus_type_written_as_a_path_is_flagged
    source = <<~RUST
      use magnus::value;
      fn f(a: Vec<magnus::RString>, b: Vec<::magnus::RArray>, c: Vec<value::Opaque<u8>>, d: Vec<magnus :: Value>) {}
    RUST

    assert_equal [
      "x.rs:2: Vec<magnus::RString> holds RString",
      "x.rs:2: Vec<::magnus::RArray> holds RArray",
      "x.rs:2: Vec<value::Opaque<u8>> holds Opaque",
      "x.rs:2: Vec<magnus :: Value> holds Value",
    ], violations(source)
  end

  def test_a_renamed_import_is_flagged_by_the_type_it_names
    source = "use magnus::{value::Opaque as Wrapped, RString as Text};\nfn f(a: Vec<Text>, b: Vec<Wrapped<u8>>) {}\n"

    assert_equal ["x.rs:2: Vec<Text> holds RString", "x.rs:2: Vec<Wrapped<u8>> holds Opaque"], violations(source)
  end

  def test_a_glob_import_from_magnus_brings_every_name
    assert_equal ["x.rs:2: Vec<Value> holds Value"], violations("use magnus::*;\nfn f(a: Vec<Value>) {}\n")
    assert_equal ["x.rs:2: Vec<Value> holds Value"], violations("use magnus::value::*;\nfn f(a: Vec<Value>) {}\n")
  end

  # Time and Mutex are std's and the time crate's too, and Error is
  # std::io's, so a name is magnus's only where the file imports it from
  # magnus.
  def test_a_name_another_crate_defines_is_left_alone
    source = <<~RUST
      use std::io::Error;
      use std::sync::{Arc, Mutex};
      use time::OffsetDateTime as Time;
      fn f(a: Arc<Mutex<u8>>, b: Vec<Time>, c: Arc<Error>, d: Box<dyn std::error::Error>, e: Vec<String>) {}
    RUST

    assert_equal [], violations(source)
  end

  def test_a_name_imported_from_magnus_among_other_crates_is_flagged
    source = <<~RUST
      use std::sync::Arc;
      use magnus::{Error, Time};
      fn f(a: Arc<Error>, b: Vec<Time>) {}
    RUST

    assert_equal ["x.rs:3: Arc<Error> holds Error", "x.rs:3: Vec<Time> holds Time"], violations(source)
  end

  def test_a_use_tree_is_read_in_every_form
    source = <<~RUST
      use magnus::{
          self,
          prelude::*,
          typed_data::{self, Obj},
          value::{Opaque as Wrapped, ReprValue},
      };
      fn f(a: Vec<magnus::RString>, b: Vec<typed_data::Foo>, c: Vec<RString>) {}
    RUST

    assert_equal ["x.rs:7: Vec<magnus::RString> holds RString"], violations(source)
  end

  def test_what_comments_and_strings_say_is_not_code
    source = <<~'RUST'
      use magnus::{RString, Value};
      // A `Vec<Value>` let a collector free it.
      /// Registering them (`BoxValue`) edits `Vec<RString>`.
      /* a Vec<Value>
         /* nested Vec<RString> */ still Vec<Value> */
      fn f() {
          let a = "Vec<Value>";
          let b = r#"a "quoted" Vec<RString>"#;
          let c = "an \" escape Vec<Value>";
          let d = '"'; let e = '\''; let f: &'static str = "x";
          let g: Vec<RString> = todo!();
      }
    RUST

    assert_equal ["x.rs:11: Vec<RString> holds RString"], violations(source)
  end

  def test_a_container_of_other_types_and_one_that_never_closes_pass
    source = "use magnus::Value;\nfn f(a: Vec<String>, b: Result<RString, Error>, c: Option<Value>, d: [Value; 2], e: &[Value]) {}\nlet x = Vec < 3;\nVec<Value\n"

    assert_equal [], violations(source)
  end

  def test_an_arrow_in_an_argument_does_not_close_it
    source = "use magnus::Value;\nfn f(a: Box<dyn Fn(u8) -> Value>) {}\n"

    assert_equal ["x.rs:2: Box<dyn Fn(u8) -> Value> holds Value"], violations(source)
  end

  def test_a_gems_violations_read_its_extension_against_the_magnus_its_workspace_patches
    Dir.mktmpdir do |root|
      magnus = File.join(root, "gems/x/vendor/magnus_magnus/src")
      source = File.join(root, "gems/x/ext/ferro_x/src")
      FileUtils.mkdir_p([magnus, source, File.join(root, "gems/x/ext/ferro_x/target/debug")])
      File.write(File.join(magnus, "lib.rs"), "impl ReprValue for RString {}\n#{RubyObjectsOnHeap::HOLDERS.map { |n| "pub struct #{n};\n" }.join}")
      File.write(File.join(source, "lib.rs"), "use magnus::RString;\nfn f(a: Vec<RString>) {}\n")
      File.write(File.join(source, "ok.rs"), "fn f(a: Vec<u8>) {}\n")
      File.write(File.join(root, "gems/x/ext/ferro_x/target/debug/build.rs"), "use magnus::RString;\nfn f(a: Vec<RString>) {}\n")
      File.write(File.join(root, "gems/x/Cargo.lock"), %([[package]]\nname = "magnus"\nversion = "0.9.4"\n))
      File.write(File.join(root, "gems/x/Cargo.toml"), %([patch.crates-io]\nmagnus = { path = "vendor/magnus_magnus" }\n))
      gem = Struct.new(:dir, :short_name).new(File.join(root, "gems/x"), "x")

      assert_equal ["#{source}/lib.rs:2: Vec<RString> holds RString"], RubyObjectsOnHeap.gem_violations(gem)
    end
  end

  def test_a_gem_that_locks_no_magnus_has_nothing_to_read
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "gems/y/ext/ferro_y/src"))
      File.write(File.join(root, "gems/y/ext/ferro_y/src/lib.rs"), "fn f(a: Vec<u64>) {}\n")
      File.write(File.join(root, "gems/y/Cargo.lock"), %([[package]]\nname = "rb-sys"\nversion = "0.9.130"\n))
      gem = Struct.new(:dir, :short_name).new(File.join(root, "gems/y"), "y")

      assert_equal [], RubyObjectsOnHeap.gem_violations(gem)
    end
  end

  def test_every_gems_native_layer_keeps_ruby_objects_off_the_heap
    by_gem = Tracked.files(ROOT, "gems/*/ext/**/*.rs").group_by { |file| file.split("/")[1] }

    refute_empty by_gem
    by_gem.each do |name, files|
      unless RubyObjectsOnHeap.takes_magnus?(File.join(ROOT, "gems", name))
        files.each { |file| refute_match(/\bmagnus\b/, RubyObjectsOnHeap.code_only(File.read(File.join(ROOT, file))), file) }
        next
      end

      types = RubyObjectsOnHeap.types(RubyObjectsOnHeap.magnus_source(File.join(ROOT, "gems", name)))

      files.each do |file|
        source = File.read(File.join(ROOT, file))

        assert_equal [], RubyObjectsOnHeap.violations(file, source, types), file
        assert_equal ["#{file}:#{source.count("\n") + 3}: Vec<RString> holds RString"],
          RubyObjectsOnHeap.violations(file, "#{source}\nuse magnus::RString;\nfn probe(_: Vec<RString>) {}\n", types),
          "a literal in #{file} must not hide the code after it"
      end
    end
  end
end
