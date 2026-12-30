# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "dependent_extension"

# Another Ferro gem's extension loads once ferro-notify_rust is loaded and
# fails without it: the system's loader gives it the copy of notify-rust that
# ferro-notify_rust put in the process, and it calls notify-rust's code there.
# It takes each value ferro-notify_rust made as notify-rust's, and
# ferro-notify_rust takes those it makes. Where ferro-notify_rust, or on macOS
# ferro-time, was built with other features than the extension, requiring it
# raises before the extension loads
# (gems/notify_rust/docs/contributors/design.md, "A gem that uses
# ferro-notify_rust"). test_sharing_calls.rb and
# test/desktop/test_desktop_sharing.rb show notifications through it.
class TestSharing < Minitest::Test
  include NotifySuite

  NotifyRust = Ferro::NotifyRust
  LibraryFeatures = Ferro::Std.const_get(:LibraryFeatures)

  # Requires each of +features+ in a child Ruby that bundles nothing, and finds
  # notify-rust's library only where it loads ferro-notify_rust, and answers
  # its standard error and status.
  private def load_in_child(*features)
    includes = LIBS.flat_map { |lib| ["-I", lib] }
    Open3.capture3(UNBUNDLED.merge("PATH" => NotifySuite.path_without_native), RbConfig.ruby, *includes, "-",
      stdin_data: features.map { |feature| "require #{feature.dump}" }.join("\n")).drop(1)
  end

  # What +script+ answers in a child that has loaded the fixture's gem, with +env+
  # in its environment.
  private def with_dependent(script, env = {})
    in_child(<<~RUBY, env).first
      require #{DependentExtension.loader.dump}
      N = Ferro::NotifyRust
      D = FerroNotifyRustDependent
      #{script}
    RUBY
  end

  # ferro-notify_rust's needed gems put every library but notify-rust's in the
  # process.
  def test_the_extension_without_ferro_notify_rust_finds_no_notify_rust
    errors, status = load_in_child(*NEEDED_FEATURES, File.join(DependentExtension.folder, "dependent"))

    refute_predicate status, :success?
    assert_match(/LoadError/, errors)
  end

  # The fixture's extension records the library it imports by its file name,
  # which is ferro-notify_rust's.
  def test_the_extension_imports_the_library_ferro_notify_rust_carries
    extension = File.join(DependentExtension.folder, "dependent.#{RbConfig::CONFIG['DLEXT']}")

    assert_includes File.binread(extension), NotifySuite.dylib
  end

  private def described(features)
    features.empty? ? "without features" : "with #{features.join(', ')}"
  end

  # Requires the fixture's gem in a child, recorded as built with +records+, a
  # Hash of a gem's name to features, and answers what the child printed as it
  # failed.
  private def requiring_with(records)
    Dir.mktmpdir("ferro-notify_rust-stale") do |folder|
      FileUtils.cp(DependentExtension.loader, folder)
      records.each { |name, features| LibraryFeatures.new(name, features).write(folder) }
      errors, status = load_in_child(DependentExtension.loader(folder))

      refute_predicate status, :success?
      errors
    end
  end

  # A gem built with another of ferro-notify_rust's option sets, as after
  # ferro-notify_rust was installed again with one: requiring it gives both and
  # says to install the gem again, before the extension, whose symbols the
  # library may lack, loads.
  def test_requiring_a_gem_built_with_another_option_set_says_to_install_it_again
    built = NotifyRust::FEATURES
    other = [*built, *(%w[preview-macos-un d] - built).first(1)]

    assert_includes requiring_with("ferro-notify_rust" => other), "ferro-notify_rust is installed #{described(built)}, " \
      "and ferro-notify_rust_dependent was built #{described(other)}: " \
      "install ferro-notify_rust_dependent again, from source (LoadError)"
  end

  if PLATFORM == :macos
    # FEATURES says nothing of ferro-time's choice, which changes the names that
    # the extension imports from notify-rust's library too.
    def test_requiring_a_gem_built_with_another_choice_of_ferro_times_says_to_install_it_again
      installed = Ferro::Time::FEATURES
      other = %w[large-dates] - installed

      assert_includes requiring_with("ferro-notify_rust" => NotifyRust::FEATURES, "ferro-time" => other),
        "ferro-time is installed #{described(installed)}, " \
          "and ferro-notify_rust_dependent was built #{described(other)}: " \
          "install ferro-notify_rust_dependent again, from source (LoadError)"
    end
  end

  # Ruby that makes a value of each kind, by the name of its class.
  VALUES = {
    "Timeout" => "[N::Timeout::Default, N::Timeout::Never, N::Timeout::Milliseconds.new(0), N::Timeout::Milliseconds.new(2**32 - 1)]",
    "CloseReason" => "[N::CloseReason::Expired, N::CloseReason::Dismissed, N::CloseReason::CloseAction, N::CloseReason::Other.new(7)]",
    "NotificationResponse" => <<~RUBY.tr("\n", " "),
      r = N::NotificationResponse;
      [r::Default, r::Action.new("ok"), r::Reply.new("caf\\u00E9"), r::Closed.new(N::CloseReason::Dismissed), r::Closed.new(N::CloseReason::Other.new(9))]
    RUBY
    "ActionResponse" => <<~RUBY.tr("\n", " "),
      r = N::ActionResponse;
      [r::Custom.new("ok"), r::Closed.new(N::CloseReason::Expired), r::Closed.new(N::CloseReason::Other.new(9))]
    RUBY
    "NotificationId" => '[N::NotificationId::Xdg.new(7), N::NotificationId::Mac.new("status")]',
    "Hint" => <<~RUBY.tr("\n", " "),
      h = N::Hint;
      [h::ActionIcons.new(true), h::Category.new("email"), h::DesktopEntry.new("app"), h::ImagePath.new("/a.png"), h::Resident.new(false),
       h::SoundFile.new("/a.oga"), h::SoundName.new("bell"), h::SuppressSound.new(true), h::Transient.new(true), h::X.new(-1), h::Y.new(2),
       h::Urgency.new(h.const_get(:URGENCY)::Critical), h::Custom.new("k", "v"), h::CustomInt.new("k", -3), h::Invalid]
    RUBY
    "Urgency" => "u = N::Hint.const_get(:URGENCY); [u::Low, u::Normal, u::Critical]",
    "ServerInformation" => '[N::ServerInformation.new(name: "dunst", vendor: "knopwob", version: "1.12", spec_version: "1.2")]',
    "Notification" => <<~RUBY.tr("\n", " "),
      n = N::Notification.new.summary("caf\\u00E9").subtitle("s").body("b").icon("i").sound_name("bell").image_path("/a.png").action("ok", "OK").timeout(N::Timeout::Never);
      [n, n.dup.freeze, N::Notification.new]
    RUBY
  }.merge(
    case
    when PLATFORM == :linux
      {
        "Image" => '[N::Image.from_rgb(2, 1, "\\x01" * 6), N::Image.from_rgba(1, 1, "\\x02" * 4)]',
        "DbusStack" => "[N::DbusStack::Dbus, N::DbusStack::Zbus]",
      }
    when NS
      {
        "MacOsError" => <<~RUBY.tr("\n", " "),
          [N::MacOsError::Application.new(N::ApplicationError::AlreadySet.new("a.b")), N::MacOsError::Notification.new(N::NotificationError::UnableToDeliver.new)]
        RUBY
        "ApplicationError" => '[N::ApplicationError::AlreadySet.new("a.b"), N::ApplicationError::CouldNotSet.new("")]',
        "NotificationError" => "%i[ScheduleInThePast UnableToSchedule UnableToDeliver].map { |name| N::NotificationError.const_get(name).new }",
      }
    when UN
      {
        "InterruptionLevel" => "%i[Passive Active TimeSensitive Critical].map { |name| N::InterruptionLevel.const_get(name) }",
        "AuthorizationStatus" => "%i[NotDetermined Denied Authorized Provisional Ephemeral Unknown].map { |name| N::AuthorizationStatus.const_get(name) }",
        "NotificationSettingStatus" => "%i[NotSupported Disabled Enabled Unknown].map { |name| N::NotificationSettingStatus.const_get(name) }",
        "NotificationSettings" => <<~RUBY.tr("\n", " "),
          s = N::NotificationSettingStatus;
          [N::NotificationSettings.new(N::AuthorizationStatus::Denied, s::Enabled, s::NotSupported, s::Disabled, s::Unknown, s::Enabled)]
        RUBY
        "MacOsError" => "%i[NoBundleIdentifier NotificationRejected ResponseDeliveryInterupted MainThreadNotRunning].map { |name| N::MacOsError.const_get(name).new }",
      }
    else
      {}
    end
  ).freeze

  # notify-rust's Debug text shows every field of a value, so the value the
  # extension took, the one it made, and the one Ruby has all read alike.
  VALUES.each do |name, values|
    define_method(:"test_each_#{name}_crosses_with_its_fields_and_comes_back") do
      seen = with_dependent(<<~RUBY)
        values = begin
          #{values}
        end
        values.map do |value|
          back = D.pass(#{name.dump}, value)
          [back.class == value.class, back.debug == value.debug, D.debug(#{name.dump}, value) == value.debug]
        end.uniq
      RUBY

      assert_equal [[true] * 3], seen
    end
  end

  # A unit variant is a constant, so Ruby code may compare one that another gem
  # made with equal?.
  def test_a_variant_without_data_comes_back_as_its_constant
    seen = with_dependent(<<~RUBY)
      { "Timeout" => N::Timeout::Never, "CloseReason" => N::CloseReason::Expired, "NotificationResponse" => N::NotificationResponse::Default,
        "Hint" => N::Hint::Invalid, "Urgency" => N::Hint.const_get(:URGENCY)::Low }.map { |name, value| D.pass(name, value).equal?(value) }.uniq
    RUBY

    assert_equal [true], seen
  end

  # Naming Urgency warns on macOS, where notify-rust deprecates its export, and
  # a caller who passes a value names nothing.
  def test_an_urgency_crosses_without_a_deprecation_warning
    _, warned = in_child(<<~RUBY)
      require #{DependentExtension.loader.dump}
      Warning[:deprecated] = true
      FerroNotifyRustDependent.pass("Urgency", Ferro::NotifyRust::Hint.const_get(:URGENCY)::Low).debug
    RUBY

    assert_empty warned
  end

  # A notification crosses as a copy, as notify-rust's methods take &self, and a
  # function that takes &mut changes the Ruby object.
  def test_a_notification_crosses_as_a_copy_and_changes_in_place
    apart, kept, changed, refused = with_dependent(<<~RUBY)
      original = N::Notification.new.summary("original")
      copy = D.pass("Notification", original)
      copy.summary("changed")
      apart = [original.summary, copy.summary]
      D.set_summary(original, "in place")
      refused = begin
        D.set_summary(original.dup.freeze, "x")
      rescue FrozenError => e
        e.class.name
      end
      [apart, D.made.summary, original.summary, refused]
    RUBY

    assert_equal %w[original changed], apart
    assert_equal "made", kept
    assert_equal "in place", changed
    assert_equal "FrozenError", refused
  end

  def test_an_object_of_another_class_is_refused_as_a_wrong_argument
    messages = with_dependent(<<~RUBY)
      #{[*VALUES.keys, 'Error'].inspect}.map do |name|
        D.pass(name, Object.new)
      rescue TypeError => e
        e.message
      end
    RUBY

    assert_equal [*VALUES.keys, "Error"].map { |name| "wrong argument type Object (expected Ferro::NotifyRust::#{name})" }, messages
  end

  VARIANTS = %w[Parse SpecVersion Conversion ImplementationMissing].freeze

  # An error of notify-rust's that another gem meets is the exception that
  # ferro-notify_rust raises for it, and goes back to that gem as the error,
  # through a dup, and through another Ractor.
  def test_each_error_the_extension_meets_is_ferro_notify_rusts_exception
    seen = with_dependent(<<~RUBY)
      #{[*VARIANTS, 'no server'].inspect}.map do |name|
        D.fail(name)
      rescue N::Error => error
        sent = Ractor.new(error) { |each| FerroNotifyRustDependent.debug("Error", each) }.value
        [error.class.name, error.debug.include?(error.class.name.split("::").last),
         [D.debug("Error", error), D.debug("Error", error.dup), D.debug("Error", D.pass("Error", error)), sent].uniq == [error.debug]]
      end
    RUBY

    assert_equal [*VARIANTS, "Msg"].map { |name| ["Ferro::NotifyRust::Error::#{name}", true, true] }, seen
  end

  # An exception that ferro-notify_rust raised goes to another gem as the error.
  def test_an_error_ferro_notify_rust_met_reaches_the_extension
    same = with_dependent(<<~RUBY)
      begin
        N::Hint.const_get(:URGENCY).from_str("urgent")
      rescue N::Error => error
        D.debug("Error", error) == error.debug
      end
    RUBY

    assert same
  end

  # One that Ruby code made, or Marshal loaded, stands for the error its class
  # and text make, and for none where the variant holds another crate's error.
  def test_an_exception_without_an_error_stands_for_its_text_or_for_none
    made, loaded, refused = with_dependent(<<~RUBY)
      e = N::Error
      made = [e::Msg.new("m"), e::SpecVersion.new("1"), e::Conversion.new("c"), e::ImplementationMissing.new, Class.new(e::Msg).new("sub")]
      of = -> (error) { D.debug("Error", error) }
      raised = -> (name) { D.fail(name) rescue Marshal.load(Marshal.dump($!)) }
      refused = [e.new("notify-rust panicked: boom"), e::Parse.new("p"), raised.("Parse")].map do |error|
        of.(error)
      rescue TypeError => refusal
        refusal.message
      end
      [made.map { |error| of.(error) == error.debug }.uniq, of.(raised.("no server")), refused]
    RUBY

    assert_equal [true], made
    assert_equal 'Error { kind: Msg("no server") }', loaded
    assert_equal ["Ferro::NotifyRust::Error", *["Ferro::NotifyRust::Error::Parse"] * 2].map { |name| "#{name} holds none of notify-rust's errors" }, refused
  end

  if PLATFORM == :linux
    # What notify-rust answers without a server holds zbus's error, or dbus-rs's.
    def test_a_connections_error_goes_back_to_the_extension
      name, same = with_dependent(<<~RUBY, "DBUS_SESSION_BUS_ADDRESS" => "unix:path=/nonexistent/bus")
        begin
          N::Notification.new.show
        rescue N::Error => error
          [error.class.name, D.debug("Error", D.pass("Error", error)) == error.debug]
        end
      RUBY

      assert_equal "Ferro::NotifyRust::Error::#{ZBUS ? 'Zbus' : 'Dbus'}", name
      assert same
    end

    def test_each_image_error_goes_back_to_the_extension
      seen = with_dependent(<<~RUBY)
        calls = [-> { N::Image.from_rgb(1, 1, "") }, -> { N::Image.open("/nonexistent.png") }, -> { D.open_image("/nonexistent.png") }]
        raised = calls.map do |call|
          call.()
        rescue N::ImageError => error
          error
        end
        made = %i[TooBig WrongDataSize CantConvert].map { |name| N::ImageError.const_get(name).new }
        refused = begin
          D.pass("ImageError", N::ImageError::CantOpen.new("x"))
        rescue TypeError => e
          e.message
        end
        [raised.map { |error| [error.class.name, error.source.class.name] },
         [*raised, *made].map { |error| D.debug("ImageError", D.pass("ImageError", error)) == error.debug }.uniq, refused]
      RUBY

      cant_open = ["Ferro::NotifyRust::ImageError::CantOpen", "Errno::ENOENT"]

      assert_equal [["Ferro::NotifyRust::ImageError::WrongDataSize", "NilClass"], cant_open, cant_open], seen[0]
      assert_equal [true], seen[1]
      assert_equal "Ferro::NotifyRust::ImageError::CantOpen holds none of notify-rust's errors", seen[2]
    end

    # The fixture's module, loaded in this process, where the suite's server is.
    private def other_gem
      require DependentExtension.loader
      Object.const_get(:FerroNotifyRustDependent)
    end

    # A handle has one type record, the library's (docs/contributors/adr/010.md),
    # so either gem waits on, changes, updates, and closes what the other showed.
    def test_a_handle_that_either_gem_showed_is_one_the_other_uses
      require_server
      dependent = other_gem
      theirs = dependent.show(NotifyRust::Notification.new.summary("theirs"))
      theirs.summary("changed by ferro-notify_rust").update
      ours = NotifyRust::Notification.new.summary("ours").show
      dependent.set_summary(ours, "changed by the other gem")
      dependent.update(ours)

      assert_operator theirs.id, :>, 0
      assert_equal ours.id, dependent.id(ours)
      assert_equal "changed by the other gem", ours.summary
      dependent.close(ours)
      theirs.close

      [-> { ours.id }, -> { dependent.id(theirs) }].each do |call|
        assert_equal "Ferro::NotifyRust::NotificationHandle consumed by NotificationHandle#close", assert_raises(IOError, &call).message
      end
    end

    # The action the person chose reaches a wait in either gem.
    def test_an_action_reaches_a_wait_in_the_other_gem
      require_server
      dependent = other_gem
      ours = lambda do |handle|
        answer = nil
        handle.wait_for_response { |response| answer = response }
        answer
      end
      [[:show.to_proc, dependent.method(:wait_for_response)], [dependent.method(:show), ours]].each do |show, wait|
        handle = show.(NotifyRust::Notification.new.summary("choose").action("yes", "Yes"))
        before = Server.match_rules("ActionInvoked")
        id = handle.id
        sender = Thread.new do
          sleep 0.05 until Server.listening_since?("ActionInvoked", before)
          Server.signal("ActionInvoked", "uint32:#{id}", "string:yes")
        end

        assert_equal ["yes"], wait.(handle).to_a
        sender.join
      end
    end
  end

  if PLATFORM == :macos
    # mac-notification-sys takes the application once for a program, so the
    # first set_application wins whichever gem makes it.
    def test_the_first_set_application_of_either_gem_wins
      already_set = [
        NS ? "Ferro::NotifyRust::MacOsError::Application" : "Ferro::NotifyRust::Error::MacNotificationSys",
        "Application 'com.apple.finder' can only be set once.",
      ]
      calls = { ours: "N.set_application(id)", theirs: "D.set_application(id)" }
      calls.to_a.permutation.each do |order|
        outcome = with_dependent(<<~RUBY)
          Warning[:deprecated] = false
          id = "com.apple.finder"
          first = #{order[0].last}
          second = begin
            #{order[1].last}
          rescue N::Error, *(N::MacOsError if N.const_defined?(:MacOsError)) => e
            [e.class.name, e.message]
          end
          [first, second]
        RUBY

        assert_equal [nil, already_set], outcome, order.map(&:first).inspect
      end
    end
  end

  if UN
    # set_application hides from notify-rust's check that the process has no
    # bundle, and a show would then end the process
    # (ext/ferro_notify_rust_core/src/bundle.rs), so the library refuses the
    # show, whichever gem made either call.
    def test_a_show_outside_a_bundle_raises_whichever_gem_set_the_application
      { "N.set_application(id)" => "D.show(note)", "D.set_application(id)" => "note.show", "nil" => "D.show(note)" }.each do |set, show|
        outcome = with_dependent(<<~RUBY)
          Warning[:deprecated] = false
          id = "com.apple.finder"
          note = N::Notification.new.summary("outside")
          #{set}
          begin
            #{show}
          rescue N::Error::MacUserNotifications => e
            e.debug
          end
        RUBY

        assert_equal "Error { kind: MacUserNotifications(NoBundleIdentifier) }", outcome, "#{set}; #{show}"
      end
    end
  end
end
