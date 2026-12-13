# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT
#++

require "test_helper"

# The fake zenity stands in for the portal backend's fallback, which only a
# Linux build without GTK has, so the file runs for that build and no other.
return unless RfdSuite::PORTAL

# Real Linux dialogs, answered by a stand-in for zenity.
#
# rfd's portal backend asks the XDG desktop portal over D-Bus and, when
# that fails, runs zenity (src/backend/xdg_desktop_portal.rs:97-112); its
# message dialogs always run zenity (:298-342). With D-Bus pointed at a
# socket that does not exist and a fake zenity first on PATH, every
# terminal method runs rfd's own code end to end: rfd builds zenity's
# arguments, the fake records them and answers as zenity would, and rfd
# turns the answer into its result (src/backend/linux/zenity.rs). Each
# runs in a child process with that environment.
class TestLinuxDialogs < Minitest::Test
  include RfdSuite

  FAKE_ZENITY = <<~SH
    #!/bin/sh
    printf '%s\\0' "$@" > "$FAKE_ZENITY_LOG"
    pwd > "$FAKE_ZENITY_LOG.pwd"
    [ -z "$FAKE_ZENITY_GATE" ] || cat "$FAKE_ZENITY_GATE" > /dev/null
    sleep "${FAKE_ZENITY_SLEEP:-0}"
    printf '%s' "$FAKE_ZENITY_OUTPUT"
    exit "${FAKE_ZENITY_STATUS:-0}"
  SH

  # The folder that holds each test's fake zenity, its logs, and its
  # sockets: the first of /dev/shm, which is memory, and the system's
  # temporary folder where a script runs. The pre-push hook compiles every
  # crate beside the tests, and the disk it saturates then makes a child that
  # creates or truncates a file there wait, in one run for 28 s and in
  # another for 45, past CHILD_LIMIT. Memory has no disk to wait for.
  # Some systems mount /dev/shm without permission to run what is in it,
  # which the trial script finds out.
  def self.scratch
    @scratch ||= ["/dev/shm", Dir.tmpdir].find do |parent|
      Dir.mktmpdir("ferro-rfd-trial", parent) do |trial|
        script = File.join(trial, "trial")
        File.write(script, "#!/bin/sh\n")
        File.chmod(0o755, script)
        system(script)
      end
    rescue SystemCallError
      false
    end
  end

  def setup
    @dir = Dir.mktmpdir("ferro-rfd", self.class.scratch)
    @bin = File.join(@dir, "bin")
    Dir.mkdir(@bin)
    File.write(File.join(@bin, "zenity"), FAKE_ZENITY)
    File.chmod(0o755, File.join(@bin, "zenity"))
    @log = File.join(@dir, "zenity.log")
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir
  end

  # Runs +script+ in a child whose zenity is the fake, first on +path+,
  # which prints +output+ and exits with +status+ after +sleep+ seconds,
  # and, given a +gate+ FIFO, only once something writes to it. Returns
  # the script's value and the arguments rfd passed zenity (nil if it
  # never ran).
  private def answer(script, output: "", status: 0, sleep: 0, gate: "", path: "#{@bin}:/usr/bin:/bin")
    env = {
      "PATH" => path,
      "DBUS_SESSION_BUS_ADDRESS" => "unix:path=#{File.join(@dir, 'no-bus')}",
      "FAKE_ZENITY_LOG" => @log,
      "FAKE_ZENITY_OUTPUT" => output,
      "FAKE_ZENITY_STATUS" => status.to_s,
      "FAKE_ZENITY_SLEEP" => sleep.to_s,
      "FAKE_ZENITY_GATE" => gate,
    }
    value, = in_child(script, env)
    [value, File.exist?(@log) ? File.read(@log).split("\0") : nil]
  end

  def test_pick_file_passes_the_options_and_returns_the_path
    path, args = answer(<<~RUBY, output: "/home/me/notes one.txt\n")
      Ferro::Rfd::FileDialog.new.add_filter("text", ["txt", "rs"]).set_file_name("notes.txt").pick_file
    RUBY

    assert_equal "/home/me/notes one.txt", path
    assert_equal [
      "--no-markup",
      "--file-filter",
      "text | *.txt *.rs",
      "--filename",
      "notes.txt",
      "--file-selection",
], args
  end

  # rfd asks zenity for one path per line when it may get several
  # (src/backend/linux/zenity.rs:105-143).
  def test_each_file_dialog_call_asks_zenity_for_its_kind
    cases = {
      "pick_files" => [["--file-selection", "--multiple", "--separator=\n"], "/a\n/b", %w[/a /b]],
      "pick_folder" => [%w[--file-selection --directory], "/a\n", "/a"],
      "pick_folders" => [["--file-selection", "--directory", "--multiple", "--separator=\n"], "/a\n/b\n", %w[/a /b]],
      "save_file" => [%w[--file-selection --save --confirm-overwrite], "/a.txt\n", "/a.txt"],
    }
    # One child makes every call, so the test starts one Ruby, not four:
    # a call changes the environment its zenity inherits, and reads the
    # arguments the fake recorded before the next call overwrites them.
    outputs = cases.transform_values { |(_, output, _)| output }
    results, = answer(<<~RUBY)
      #{outputs.inspect}.map do |call, output|
        ENV["FAKE_ZENITY_OUTPUT"] = output
        [call, Ferro::Rfd::FileDialog.new.public_send(call), File.read(ENV.fetch("FAKE_ZENITY_LOG")).split("\\0")]
      end
    RUBY

    assert_equal cases.keys, results.map(&:first)
    results.each do |call, result, args|
      flags, _, expected = cases.fetch(call)

      assert_equal expected, result, call
      assert_equal ["--no-markup", *flags], args, call
    end
  end

  # rfd strips only the newline zenity prints after its answer, and splits
  # several paths at newlines, so a name with a bar or with spaces at
  # either end stays whole (zenity.rs:89-115).
  def test_a_path_keeps_its_bars_and_spaces
    assert_equal "/notes | draft ", answer("Ferro::Rfd::FileDialog.new.pick_file", output: "/notes | draft \n").first
    assert_equal ["/a|b ", "/ c"], answer("Ferro::Rfd::FileDialog.new.pick_files", output: "/a|b \n/ c\n").first
  end

  # rfd runs zenity in the starting directory (zenity.rs:69-71), and asks
  # for every file where an extension is "*" or empty (:53-59).
  def test_zenity_starts_in_the_directory_and_takes_a_match_all_filter
    folder = File.join(@dir, "start")
    Dir.mkdir(folder)
    _, args = answer(<<~RUBY)
      Ferro::Rfd::FileDialog.new.set_directory(#{folder.dump}).add_filter("All", ["*", ""]).pick_file
    RUBY

    assert_equal ["--no-markup", "--file-filter", "All | * *", "--file-selection"], args
    assert_equal File.realpath(folder), File.read("#{@log}.pwd").chomp
  end

  # zenity exits 1 when the user cancels. rfd returns None for one path,
  # and an empty list for several (zenity.rs:94-115).
  def test_a_cancelled_dialog_returns_nil_or_an_empty_list
    assert_nil answer("Ferro::Rfd::FileDialog.new.pick_file", status: 1).first
    assert_equal [], answer("Ferro::Rfd::FileDialog.new.pick_files", status: 1).first
  end

  # Without the portal or zenity, rfd logs and returns None
  # (xdg_desktop_portal.rs:104-111) or Cancel (:314-317).
  def test_without_zenity_a_dialog_answers_nothing_at_once
    empty = File.join(@dir, "empty")
    Dir.mkdir(empty)

    assert_nil answer("Ferro::Rfd::FileDialog.new.pick_file", path: empty).first
    assert_equal "Cancel", answer("Ferro::Rfd::MessageDialog.new.show.to_s", path: empty).first
  end

  # rfd's terminal methods take self (src/file_dialog.rs:144-201,
  # src/message_dialog.rs:81-84), so a dialog works once: the second call
  # raises IOError, and zenity runs once.
  def test_a_terminal_method_uses_the_dialog_up
    messages, = answer(<<~RUBY, output: "/a\n")
      [Ferro::Rfd::FileDialog.new, Ferro::Rfd::MessageDialog.new].map do |dialog|
        dialog.is_a?(Ferro::Rfd::FileDialog) ? dialog.pick_file : dialog.show
        dialog.debug
      rescue IOError => e
        e.message
      end
    RUBY

    assert_equal [
      "Ferro::Rfd::FileDialog consumed by FileDialog#pick_file",
      "Ferro::Rfd::MessageDialog consumed by MessageDialog#show",
], messages
  end

  def test_a_message_passes_its_level_title_and_text
    result, args = answer(<<~RUBY)
      Ferro::Rfd::MessageDialog.new.set_level(Ferro::Rfd::MessageLevel::Warning)
        .set_title("Careful").set_description("Disk almost full").show.to_s
    RUBY

    assert_equal "Ok", result
    assert_equal ["--no-markup", "--warning", "--title", "Careful", "--text", "Disk almost full"], args
  end

  # rfd's mapping of zenity's answers (zenity.rs:156-244). A custom OK
  # button answers with its label (:182-185).
  def test_each_set_of_buttons_maps_zenitys_answer_to_rfds_result
    cases = [
      ["OkCustom.new('Got it')", 0, "", "Custom(Got it)", %w[--info --title t --text d --ok-label Got\ it]],
      ["OkCancel", 1, "", "Cancel", %w[--question --title t --text d --ok-label Ok --cancel-label Cancel]],
      ["YesNo", 0, "", "Yes", %w[--question --title t --text d]],
      ["YesNo", 1, "", "No", %w[--question --title t --text d]],
      ["YesNoCancel", 0, "", "Yes", %w[--question --title t --text d --extra-button No --cancel-label Cancel]],
      ["YesNoCancel", 1, "No\n", "No", nil],
      ["YesNoCancel", 1, "", "Cancel", nil],
      [
        "OkCancelCustom.new('Save', 'Discard')",
        1,
        "",
        "Custom(Discard)",
        %w[--question --title t --text d --ok-label Save --cancel-label Discard],
],
      [
        "YesNoCancelCustom.new('Y', 'N', 'C')",
        1,
        "N\n",
        "Custom(N)",
        %w[--question --title t --text d --ok-label Y --cancel-label C --extra-button N],
],
    ]
    cases.each do |buttons, status, output, expected, expected_args|
      script = "Ferro::Rfd::MessageDialog.new.set_title('t').set_description('d')" \
        ".set_buttons(Ferro::Rfd::MessageButtons::#{buttons}).show.to_s"
      result, args = answer(script, status:, output:)

      assert_equal expected, result, buttons
      assert_equal ["--no-markup", *expected_args], args, buttons if expected_args
    end
  end

  # rfd's async dialogs here start nothing until polled
  # (xdg_desktop_portal.rs:19-34): zenity runs only once value is called.
  def test_an_async_dialog_runs_when_its_value_is_asked_for
    (before, handle), = answer(<<~RUBY, output: "/home/me/a.txt\n")
      future = Ferro::Rfd::AsyncFileDialog.new.pick_file
      sleep 0.2
      before = File.exist?(ENV.fetch("FAKE_ZENITY_LOG"))
      [before, future.value.path]
    RUBY

    refute before
    assert_equal "/home/me/a.txt", handle
    assert_equal "Yes", answer("Ferro::Rfd::AsyncMessageDialog.new.set_buttons(Ferro::Rfd::MessageButtons::YesNo)" \
      ".show.value.to_s").first
  end

  # While zenity runs, other Ruby threads run: the dialog released the GVL.
  def test_a_dialog_lets_other_threads_run_while_it_is_open
    ticks, = answer(<<~RUBY, output: "/a\n", sleep: 1)
      ticks = 0
      Thread.new { loop { ticks += 1; sleep 0.01 } }
      sleep 0.05
      before = ticks
      Ferro::Rfd::FileDialog.new.pick_file
      ticks - before
    RUBY

    assert_operator ticks, :>=, 20
  end

  # A dialog begun with an interrupt pending that Ruby will not run yet
  # still runs with the GVL released (RfdSuite::WHILE_RAISING). zenity
  # answers only once the opener writes to its gate, and the opener writes
  # only once the picking thread sleeps in the dialog, so the answer
  # proves the opener ran while the dialog was open; a dialog that held
  # the GVL would never end, and the child would be killed.
  def test_a_dialog_begun_while_raising_with_an_interrupt_pending_releases_the_gvl
    gate = File.join(@dir, "gate")
    File.mkfifo(gate)
    path, args = answer(<<~RUBY, output: "/picked\n", gate:)
      #{WHILE_RAISING}
      picker = Thread.current
      opener = Thread.new do
        Thread.pass until picker.status == "sleep"
        File.write(#{gate.dump}, "open")
      end
      path = WhileRaising.run { Thread.current.wakeup; Ferro::Rfd::FileDialog.new.pick_file }
      opener.join
      path
    RUBY

    assert_equal "/picked", path
    assert_equal %w[--no-markup --file-selection], args
  end
end
