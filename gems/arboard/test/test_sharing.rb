# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "dependent_extension"
require "json"

# Another Ferro gem's extension loads once ferro-arboard is loaded and fails
# without it: the system's loader gives it the copy of arboard that
# ferro-arboard put in the process, and it calls arboard's code there. It takes
# each value ferro-arboard made as arboard's, and ferro-arboard takes those it
# makes. Where ferro-arboard was built with other features than the extension,
# requiring it raises before the extension loads
# (gems/arboard/docs/contributors/design.md, "A gem that uses ferro-arboard").
# test/desktop/test_desktop_sharing.rb uses the clipboard through it.
class TestSharing < Minitest::Test
  include ClipboardSuite

  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # The output, standard error, and status of +script+ in a child Ruby that
  # bundles nothing, and finds arboard's library only where it loads
  # ferro-arboard.
  private def run_alone(script)
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    Open3.capture3(UNBUNDLED.merge("PATH" => ClipboardSuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: script)
  end

  # Requires each of +features+ in such a child, and answers its standard
  # error and status.
  private def load_in_child(*features)
    run_alone(features.map { |feature| "require #{feature.dump}" }.join("\n")).drop(1)
  end

  # What +script+ answers in a child that has loaded the fixture's gem.
  private def with_dependent(script)
    output, errors, status = run_alone(<<~RUBY)
      require "json"
      require #{DependentExtension.loader.dump}
      A = Ferro::Arboard
      D = FerroArboardDependent
      print JSON.generate([begin
        #{script}
      end])
    RUBY
    assert_predicate status, :success?, errors
    JSON.parse(output).first
  end

  # ferro-arboard's needed gems put every library but arboard's in the
  # process.
  def test_the_extension_without_ferro_arboard_finds_no_arboard
    errors, status = load_in_child(*NEEDED_FEATURES, File.join(DependentExtension.folder, "dependent"))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension records the library it imports by its file name,
  # which is ferro-arboard's.
  def test_the_extension_imports_the_library_ferro_arboard_carries
    extension = File.join(DependentExtension.folder, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), ClipboardSuite.dylib
  end

  # A gem built with ferro-arboard's other option set, as after ferro-arboard
  # was installed again with the other: requiring it gives both and says to
  # install the gem again, before the extension, whose symbols the library
  # may lack, loads.
  def test_requiring_a_gem_built_with_the_other_option_set_says_to_install_it_again
    other = %w[wayland-data-control] - Ferro::Arboard::FEATURES
    described = -> (features) { features.empty? ? "without features" : "with #{features.join(', ')}" }
    Dir.mktmpdir("ferro-arboard-stale") do |folder|
      FileUtils.cp(DependentExtension.loader, folder)
      LibraryFeatures.new("ferro-arboard", other).write(folder)
      errors, status = load_in_child(DependentExtension.loader(folder))

      refute_predicate status, :success?
      assert_includes errors, "ferro-arboard is installed #{described.call(Ferro::Arboard::FEATURES)}, " \
        "and ferro-arboard_dependent was built #{described.call(other)}: " \
        "install ferro-arboard_dependent again, from source (LoadError)"
    end
  end

  # An ImageData has no equality of arboard's, so its fields are compared,
  # and the bytes are kept as ferro-arboard's own are, frozen and binary.
  def test_an_image_crosses_with_its_fields_and_comes_back
    seen = with_dependent(<<~RUBY)
      images = [
        A::ImageData.new(width: 2, height: 1, bytes: (0..7).to_a.pack("C*")),
        A::ImageData.new(width: 0, height: 0, bytes: ""),
        A::ImageData.new(width: 2**40, height: 3, bytes: "\\u00E9 not binary"),
        Class.new(A::ImageData).new(width: 1, height: 1, bytes: "\\0" * 4),
      ]
      images.map do |image|
        back = D.pass("ImageData", image)
        [back.to_h == image.to_h, back.class == A::ImageData, back.bytes.frozen?, back.bytes.encoding == Encoding::BINARY,
         D.debug("ImageData", image) == image.debug]
      end.uniq
    RUBY

    assert_equal [[true] * 5], seen
  end

  def test_ruby_takes_an_image_the_extension_made
    width, height, bytes, shareable = with_dependent(<<~RUBY)
      image = D.made_image
      [image.width, image.height, image.bytes.bytes, Ractor.shareable?(image)]
    RUBY

    assert_equal [2, 1, [255, 0, 0, 255, 0, 255, 0, 255]], [width, height, bytes]
    assert shareable, "the image the extension made is not frozen"
  end

  VARIANTS = %w[ContentNotAvailable ClipboardNotSupported ClipboardOccupied ConversionFailure].freeze

  # An error of arboard's that another gem meets is the exception that
  # ferro-arboard raises for it, and goes back to that gem as arboard's.
  def test_each_error_the_extension_meets_is_ferro_arboards_exception
    seen = with_dependent(<<~RUBY)
      #{[*VARIANTS, 'pasteboard unavailable'].inspect}.map do |name|
        D.fail(name)
      rescue A::Error => error
        [error.class.name, error.message, error.debug == D.debug("Error", error), error.respond_to?(:description) && error.description]
      end
    RUBY
    ours = VARIANTS.map { |name| Ferro::Arboard::Error.const_get(name).new }
    unknown = Ferro::Arboard::Error::Unknown.new("pasteboard unavailable")

    assert_equal [
      *ours.map { |error| [error.class.name, error.message, true, false] },
      [unknown.class.name, unknown.message, true, "pasteboard unavailable"],
], seen
  end

  # An exception stands for its variant, so its class is what crosses, and an
  # Unknown's description, whatever message a caller gave.
  def test_an_error_crosses_as_its_variant_and_comes_back
    seen = with_dependent(<<~RUBY)
      errors = #{VARIANTS.inspect}.flat_map { |name| [A::Error.const_get(name).new, A::Error.const_get(name).new("mine")] }
      errors << A::Error::Unknown.new("caf\\u00E9") << A::Error::Unknown.new("")
      errors << Class.new(A::Error::ClipboardOccupied).new
      errors.map do |error|
        back = D.pass("Error", error)
        [error.is_a?(back.class), back.debug == error.debug, back.message == back.class.new(*(error.description if error.respond_to?(:description))).message]
      end.uniq
    RUBY

    assert_equal [[true] * 3], seen
  end

  # ferro-arboard raises the base class for a panic, which no value of
  # arboard's Error stands for.
  def test_the_base_error_is_refused_as_no_variant
    message = with_dependent(<<~RUBY)
        D.pass("Error", A::Error.new("arboard panicked: boom"))
      rescue TypeError => e
        e.message
    RUBY

    assert_equal "Ferro::Arboard::Error is no variant of arboard's Error", message
  end

  def test_an_object_of_another_class_is_refused_as_a_wrong_argument
    messages = with_dependent(<<~RUBY)
      [
        *%w[ImageData Error].map { |name| -> { D.pass(name, Object.new) } },
        *%w[Get Set Clear].map { |name| -> { D.pass_builder(name, Object.new) } },
      ].map do |call|
        call.()
      rescue TypeError => e
        e.message
      end
    RUBY

    assert_equal %w[ImageData Error Get Set Clear].map { |name| "wrong argument type Object (expected Ferro::Arboard::#{name})" }, messages
  end

  if PLATFORM == :linux
    # A kind is one of three constants, so Ruby code may compare one that
    # another gem made with equal?.
    def test_a_selection_comes_back_as_its_constant
      same, message = with_dependent(<<~RUBY)
        kinds = A::LinuxClipboardKind
        same = [kinds::Clipboard, kinds::Primary, kinds::Secondary].map { |kind| D.pass("LinuxClipboardKind", kind).equal?(kind) }
        message = begin
          D.pass("LinuxClipboardKind", :Primary)
        rescue TypeError => e
          e.message
        end
        [same, message]
      RUBY

      assert_equal [true] * 3, same
      assert_equal "wrong argument type Symbol (expected Ferro::Arboard::LinuxClipboardKind)", message
    end
  end
end
