# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "json"
require "socket"
require "tmpdir"
require "zlib"
require "rubygems/package"
require_relative "../../tasks/crate_watch"

# Tests the daily check for crate releases newer than a gem's pin
# (docs/contributors/design/repository.md, "Watching the crates"), on a repository
# made in a temporary folder, crates.io's answers held in memory, and a
# server on the loopback interface. Nothing here reaches the internet.
class TestCrateWatch < Minitest::Test
  REGISTRY = "registry+https://github.com/rust-lang/crates.io-index"
  API = "https://crates.io/api/v1/crates"

  def setup
    @root = Dir.mktmpdir("crate-watch")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  private def lock(*packages)
    packages.map { |name, version, source| <<~TOML }.join("\n")
      [[package]]
      name = "#{name}"
      version = "#{version}"
      #{%(source = "#{source}") if source}
    TOML
  end

  # A gem folder with a lockfile that pins its crate, rb-sys, and a vendored magnus.
  private def gem_folder(short, crate, version, magnus: "0.9.3", rb_sys: "0.9.130")
    FileUtils.mkdir_p(File.join(@root, "gems", short))
    File.write(File.join(@root, "gems", short, "Cargo.lock"), lock(
      [crate, version, REGISTRY], ["magnus", magnus], ["rb-sys", rb_sys, REGISTRY], ["ferro_#{short}", "0.1.0"]
    ))
  end

  # ferro-std's folder, whose lockfile locks magnus and rb-sys and no std,
  # which comes with rustc, beside the mise.toml that pins rustc.
  private def std_folder(rustc, mise: %([tools]\nrust = "#{rustc}"\n))
    FileUtils.mkdir_p(File.join(@root, "gems", "std"))
    File.write(File.join(@root, "gems", "std", "Cargo.lock"), lock(
      ["ferro_std", "0.1.0"], ["magnus", "0.9.3"], ["rb-sys", "0.9.130", REGISTRY]
    ))
    File.write(File.join(@root, "mise.toml"), mise)
  end

  # The manifest of Rust's stable channel, as far as the watch reads it.
  private def rust_manifest(rustc) = <<~TOML.b
    manifest-version = "2"
    date = "2026-12-24"

    [pkg.cargo]
    version = "0.102.0 (6b5fa4792 2026-12-16)"

    [pkg.rustc]
    version = "#{rustc} (4fe83d837 2026-12-22)"
    git_commit_hash = "4fe83d837d4fb63f0c49e9bf5c74ea07cb8ced25"
  TOML

  private def crate_json(name, stable, newest: stable)
    JSON.generate("crate" => { "name" => name, "max_stable_version" => stable, "max_version" => newest })
  end

  # A .crate file: a gzipped tar whose entries sit under "<name>-<version>/".
  private def crate_file(name, version, files)
    tar = StringIO.new
    Gem::Package::TarWriter.new(tar) do |writer|
      files.each { |path, text| writer.add_file_simple("#{name}-#{version}/#{path}", 0o644, text.bytesize) { |io| io.write(text) } }
    end
    gz = StringIO.new
    Zlib::GzipWriter.wrap(gz) { |writer| writer.write(tar.string) }
    gz.string
  end

  # Answers each URL from a table, and records which it was asked for.
  private def registry(table)
    @asked = []
    lambda do |url|
      @asked << url
      table.fetch(url) { raise "unexpected request for #{url}" }
    end
  end

  private def full_registry(**latest)
    versions = { "url" => "2.5.9", "arboard" => "3.7.0", "magnus" => "0.9.3", "rb-sys" => "0.9.130" }.merge(latest.transform_keys(&:to_s))
    versions.to_h { |crate, version| ["#{API}/#{crate}", crate_json(crate, version)] }
  end

  def test_pins_name_the_bound_crate_rb_sys_and_the_vendored_magnus_of_each_gem
    gem_folder("url", "url", "2.5.9")
    gem_folder("notify_rust", "notify-rust", "4.19.0", magnus: "0.9.2")
    pins = CrateWatch.pins(@root)

    assert_equal [
      %w[notify_rust magnus 0.9.2],
      %w[notify_rust notify-rust 4.19.0],
      %w[notify_rust rb-sys 0.9.130],
      %w[url magnus 0.9.3],
      %w[url rb-sys 0.9.130],
      %w[url url 2.5.9],
],
      pins.map { |pin| [pin.gem, pin.crate, pin.version] }.sort
  end

  def test_a_lockfile_without_the_bound_crate_is_refused
    FileUtils.mkdir_p(File.join(@root, "gems", "url"))
    File.write(File.join(@root, "gems", "url", "Cargo.lock"), lock(["magnus", "0.9.3"], ["rb-sys", "0.9.130", REGISTRY]))

    error = assert_raises(CrateWatch::Failure) { CrateWatch.pins(@root) }
    assert_includes error.message, "gems/url/Cargo.lock"
  end

  def test_stds_pin_is_the_rustc_mise_toml_pins
    std_folder("1.100.1")

    assert_equal [%w[std magnus 0.9.3], %w[std rb-sys 0.9.130], %w[std std 1.100.1]],
      CrateWatch.pins(@root).map { |pin| [pin.gem, pin.crate, pin.version] }.sort
  end

  def test_a_mise_toml_that_pins_no_rustc_is_refused
    std_folder("1.100.1", mise: %([tools]\npython = "3.12"\n))

    error = assert_raises(CrateWatch::Failure) { CrateWatch.pins(@root) }
    assert_includes error.message, "mise.toml"
  end

  # rb-sys is both the crate ferro-rb_sys binds and one every gem links.
  def test_a_gem_that_binds_rb_sys_pins_it_once
    FileUtils.mkdir_p(File.join(@root, "gems", "rb_sys"))
    File.write(File.join(@root, "gems", "rb_sys", "Cargo.lock"), lock(["rb-sys", "0.9.130", REGISTRY]))

    assert_equal [%w[rb_sys rb-sys 0.9.130]], CrateWatch.pins(@root).map { |pin| [pin.gem, pin.crate, pin.version] }
  end

  # A gem whose crate the watch cannot find stops it for every gem.
  def test_every_gem_of_this_repository_has_pins
    root = File.expand_path("../..", __dir__)
    gems = Dir[File.join(root, "gems", "*", "Cargo.lock")].map { |lockfile| File.basename(File.dirname(lockfile)) }

    assert_equal gems.sort, CrateWatch.pins(root).map(&:gem).uniq.sort
  end

  def test_a_rust_release_newer_than_the_pinned_one_is_a_row_for_ferro_std
    std_folder("1.100.1")
    table = full_registry.merge(CrateWatch::RUST_MANIFEST => rust_manifest("1.101.0"))
    report = CrateWatch.new(root: @root, fetch: registry(table)).report

    assert_equal [%w[std ferro-std 1.100.1 1.101.0]], report.rows.map { |row| [row.crate, row.gem, row.pinned, row.latest] }
    assert_includes report.body, "| std | ferro-std | 1.100.1 | 1.101.0 |"
    refute_includes @asked, "#{API}/std"
  end

  def test_std_is_not_behind_when_the_pinned_rustc_is_the_latest
    std_folder("1.101.0")
    table = full_registry.merge(CrateWatch::RUST_MANIFEST => rust_manifest("1.101.0"))

    refute_predicate CrateWatch.new(root: @root, fetch: registry(table)).report, :behind?
  end

  def test_a_manifest_that_lists_no_rustc_is_refused
    std_folder("1.100.1")
    table = full_registry.merge(CrateWatch::RUST_MANIFEST => %(manifest-version = "2"\n))

    error = assert_raises(CrateWatch::Failure) { CrateWatch.new(root: @root, fetch: registry(table)).report }
    assert_includes error.message, CrateWatch::RUST_MANIFEST
  end

  def test_nothing_is_behind_when_every_pin_is_the_latest
    gem_folder("url", "url", "2.5.9")
    report = CrateWatch.new(root: @root, fetch: registry(full_registry)).report

    refute_predicate report, :behind?
    assert_empty report.rows
  end

  def test_a_crate_is_asked_for_once_however_many_gems_pin_it
    gem_folder("url", "url", "2.5.9")
    gem_folder("arboard", "arboard", "3.7.0")
    CrateWatch.new(root: @root, fetch: registry(full_registry)).report

    assert_equal %w[arboard magnus rb-sys url].map { |crate| "#{API}/#{crate}" }, @asked.sort
  end

  def test_a_crate_whose_latest_release_is_newer_than_a_pin_is_a_row
    gem_folder("url", "url", "2.5.8")
    report = CrateWatch.new(root: @root, fetch: registry(full_registry)).report

    assert_predicate report, :behind?
    assert_equal [["url", "ferro-url", "2.5.8", "2.5.9"]], report.rows.map { |row| [row.crate, row.gem, row.pinned, row.latest] }
  end

  def test_versions_compare_as_versions_not_as_text
    gem_folder("url", "url", "2.5.9", magnus: "0.9.10")
    report = CrateWatch.new(root: @root, fetch: registry(full_registry(magnus: "0.9.9"))).report

    refute_predicate report, :behind?
  end

  def test_the_latest_stable_release_is_the_one_compared
    gem_folder("url", "url", "2.5.9")
    table = full_registry.merge("#{API}/url" => crate_json("url", "2.5.9", newest: "3.0.0-rc.1"))

    refute_predicate CrateWatch.new(root: @root, fetch: registry(table)).report, :behind?
  end

  def test_each_gem_behind_gets_its_own_row
    gem_folder("url", "url", "2.5.8")
    gem_folder("arboard", "arboard", "3.6.0")
    report = CrateWatch.new(root: @root, fetch: registry(full_registry)).report.rows

    assert_equal [%w[arboard ferro-arboard 3.6.0 3.7.0], %w[url ferro-url 2.5.8 2.5.9]],
      report.map { |row| [row.crate, row.gem, row.pinned, row.latest] }.sort
  end

  def test_a_failed_request_is_not_taken_for_nothing_being_behind
    gem_folder("url", "url", "2.5.9")
    fetch = -> (_url) { raise CrateWatch::Failure, "crates.io answered 429" }

    assert_raises(CrateWatch::Failure) { CrateWatch.new(root: @root, fetch:).report }
  end

  def test_an_answer_without_a_stable_version_is_refused
    gem_folder("url", "url", "2.5.9")
    table = full_registry.merge("#{API}/url" => JSON.generate("crate" => { "name" => "url", "max_stable_version" => nil }))

    error = assert_raises(CrateWatch::Failure) { CrateWatch.new(root: @root, fetch: registry(table)).report }
    assert_includes error.message, "url"
  end

  RB_SYS_C = <<~C
    long impl_rstring_len(VALUE obj)
    {
      return RSTRING_LEN(obj);
    }
  C

  private def behind_in_ruby_libraries(magnus_files:, rb_sys_files:)
    gem_folder("url", "url", "2.5.9", magnus: "0.9.3")
    table = full_registry(magnus: "0.9.4", "rb-sys": "0.9.131").merge(
      "#{API}/magnus/0.9.4/download" => crate_file("magnus", "0.9.4", magnus_files),
      "#{API}/rb-sys/0.9.131/download" => crate_file("rb-sys", "0.9.131", rb_sys_files)
    )
    CrateWatch.new(root: @root, fetch: registry(table)).report
  end

  def test_the_body_says_whether_the_latest_rb_sys_and_magnus_still_pass_lengths_as_long
    report = behind_in_ruby_libraries(
      magnus_files: { "src/r_string.rs" => "RSTRING_LEN(x) as usize\n", "src/r_array.rs" => "RARRAY_LEN(x) as _\n" },
      rb_sys_files: { "src/stable_api/compiled.c" => RB_SYS_C, "src/stable_api/ruby_4_0.rs" => "" }
    )
    body = report.body

    assert_includes body, "| magnus | ferro-url | 0.9.3 | 0.9.4 |"
    assert_includes body, "| rb-sys | ferro-url | 0.9.130 | 0.9.131 |"
    assert_includes body, "`impl_rstring_len` in `src/stable_api/compiled.c` returns `long`"
    assert_includes body, "`src/stable_api/ruby_4_1.rs` does not exist"
    assert_includes body, "`src/r_string.rs` still calls `RSTRING_LEN`"
    assert_includes body, "`src/r_array.rs` still calls `RARRAY_LEN`"
  end

  def test_the_body_says_when_the_fix_may_have_come
    report = behind_in_ruby_libraries(
      magnus_files: { "src/r_string.rs" => "let n: rb_len_t = rb_str_len(x);\n", "src/r_array.rs" => "// RARRAY_LEN was\n" },
      rb_sys_files: { "src/stable_api/compiled.c" => RB_SYS_C.sub("long impl", "rb_len_t impl"), "src/stable_api/ruby_4_1.rs" => "" }
    )
    body = report.body

    assert_includes body, "returns `rb_len_t`"
    assert_includes body, "`src/stable_api/ruby_4_1.rs` exists"
    assert_includes body, "`src/r_string.rs` no longer calls `RSTRING_LEN`"
    assert_includes body, "`src/r_array.rs` no longer calls `RARRAY_LEN`"
  end

  def test_the_body_says_what_it_could_not_find_in_the_source
    report = behind_in_ruby_libraries(magnus_files: {}, rb_sys_files: { "src/stable_api/compiled.c" => "int other(void);\n" })

    assert_includes report.body, "`src/stable_api/compiled.c` has no `impl_rstring_len`"
    assert_includes report.body, "`src/r_string.rs` is not in the crate"
  end

  def test_a_crate_that_is_not_behind_gets_no_source_check
    gem_folder("url", "url", "2.5.8")
    CrateWatch.new(root: @root, fetch: registry(full_registry)).report.body

    refute(@asked.any? { |url| url.end_with?("/download") })
  end

  def test_the_body_is_the_same_for_the_same_findings
    gem_folder("url", "url", "2.5.8")
    first = CrateWatch.new(root: @root, fetch: registry(full_registry)).report.body

    assert_equal first, CrateWatch.new(root: @root, fetch: registry(full_registry)).report.body
  end

  # The tracker: what it asks of gh, and in what order.
  class Gh
    attr_reader :calls

    def initialize(listing = [])
      @listing = listing
      @calls = []
    end

    def call(*argv, stdin: nil)
      @calls << [argv, stdin]
      (argv.first(2) == %w[issue list]) ? JSON.generate(@listing) : ""
    end
  end

  private def report_with(rows)
    CrateWatch::Report.new(rows:, notes: [])
  end

  private def row
    CrateWatch::Row.new(crate: "url", gem: "ferro-url", pinned: "2.5.8", latest: "2.5.9")
  end

  def test_an_issue_is_created_when_a_crate_is_behind_and_none_is_open
    gh = Gh.new
    action = CrateWatch::Tracker.new(gh:).sync(report_with([row]))

    assert_equal :created, action
    create = gh.calls.last
    assert_equal ["issue", "create", "--title", CrateWatch::TITLE, "--body-file", "-"], create.first
    assert_equal report_with([row]).body, create.last
  end

  def test_the_open_issue_is_found_by_its_exact_title
    other = { "number" => 3, "title" => "#{CrateWatch::TITLE} (old)", "body" => "" }
    mine = { "number" => 9, "title" => CrateWatch::TITLE, "body" => "stale" }
    gh = Gh.new([other, mine])
    action = CrateWatch::Tracker.new(gh:).sync(report_with([row]))

    assert_equal :edited, action
    assert_equal [["issue", "edit", "9", "--body-file", "-"], report_with([row]).body], gh.calls.last
    assert_equal %w[issue list --state open], gh.calls.first.first.first(4)
    assert_includes gh.calls.first.first.join(" "), "--json number,title,body"
  end

  def test_an_issue_that_already_says_it_is_left_alone
    gh = Gh.new([{ "number" => 9, "title" => CrateWatch::TITLE, "body" => report_with([row]).body }])

    assert_equal :unchanged, CrateWatch::Tracker.new(gh:).sync(report_with([row]))
    assert_equal 1, gh.calls.size
  end

  def test_the_issue_is_closed_when_nothing_is_behind
    gh = Gh.new([{ "number" => 9, "title" => CrateWatch::TITLE, "body" => "old" }])
    action = CrateWatch::Tracker.new(gh:).sync(report_with([]))

    assert_equal :closed, action
    close = gh.calls.last.first
    assert_equal %w[issue close 9 --comment], close.first(4)
    assert_includes close.last, "No crate"
  end

  def test_nothing_is_created_when_nothing_is_behind_and_no_issue_is_open
    gh = Gh.new

    assert_equal :unchanged, CrateWatch::Tracker.new(gh:).sync(report_with([]))
    assert_equal 1, gh.calls.size
  end

  Status = Struct.new(:success?)

  def test_the_real_gh_runs_with_an_argument_list_and_fails_loudly
    runner = lambda do |*argv, stdin_data:|
      @ran = [argv, stdin_data]
      ["", "no auth", Status.new(false)]
    end
    error = assert_raises(CrateWatch::Failure) { CrateWatch::Gh.new(runner:).call("issue", "list", stdin: "x") }

    assert_equal [%w[gh issue list], "x"], @ran
    assert_includes error.message, "no auth"
  end

  def test_the_real_gh_returns_what_gh_printed
    runner = -> (*, stdin_data:) { ["printed", "", Status.new(true)] }

    assert_equal "printed", CrateWatch::Gh.new(runner:).call("issue", "list")
  end

  # The network client, against a server on this machine.
  private def serve(*answers)
    server = TCPServer.new("127.0.0.1", 0)
    requests = []
    thread = Thread.new do
      answers.each do |answer|
        client = server.accept
        head = +""
        head << client.readpartial(4096) until head.include?("\r\n\r\n")
        requests << head
        client.write(answer.respond_to?(:call) ? answer.call(client) : answer)
        client.close
      end
    end
    yield "http://127.0.0.1:#{server.addr[1]}", requests
  ensure
    thread&.kill
    server&.close
  end

  private def ok(body)
    "HTTP/1.1 200 OK\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}"
  end

  def test_the_client_says_what_it_asks_for_before_it_asks_and_names_the_repository
    err = StringIO.new
    serve(ok("hello")) do |base, requests|
      client = CrateWatch::Client.new(err:, pause: 0)

      assert_equal "hello", client.call("#{base}/api")
      assert_equal "Asking #{base}/api\n", err.string
      assert_match(%r{^user-agent: ferro-crate-watch \(https://github\.com/setdef/Ferro\)\r$}i, requests.first)
    end
  end

  def test_the_client_follows_a_redirect_and_says_so
    err = StringIO.new
    redirect = nil
    serve(-> (_client) { redirect.call }, ok("the crate")) do |base, _requests|
      redirect = -> { "HTTP/1.1 302 Found\r\nLocation: #{base}/static/x.crate\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" }
      client = CrateWatch::Client.new(err:, pause: 0)

      assert_equal "the crate", client.call("#{base}/download")
      assert_equal ["Asking #{base}/download\n", "Asking #{base}/static/x.crate\n"], err.string.lines
    end
  end

  def test_the_client_gives_up_on_a_redirect_loop
    err = StringIO.new
    looping = nil
    serve(*Array.new(CrateWatch::Client::REDIRECTS + 1) { -> (_client) { looping.call } }) do |base, _requests|
      looping = -> { "HTTP/1.1 302 Found\r\nLocation: #{base}/again\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" }

      error = assert_raises(CrateWatch::Failure) { CrateWatch::Client.new(err:, pause: 0).call("#{base}/again") }
      assert_includes error.message, "redirect"
    end
  end

  def test_the_client_refuses_an_answer_that_is_not_success
    serve("HTTP/1.1 429 Too Many Requests\r\nContent-Length: 0\r\nConnection: close\r\n\r\n") do |base, _requests|
      error = assert_raises(CrateWatch::Failure) { CrateWatch::Client.new(err: StringIO.new, pause: 0).call("#{base}/api") }
      assert_includes error.message, "429"
    end
  end

  def test_the_client_gives_a_server_that_never_answers_a_time_limit
    silent = -> (client) { client.read(1) }
    serve(silent) do |base, _requests|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      error = assert_raises(CrateWatch::Failure) { CrateWatch::Client.new(err: StringIO.new, pause: 0, timeout: 0.3).call("#{base}/api") }

      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
      assert_includes error.message, "#{base}/api"
    end
  end

  def test_the_client_has_a_time_limit_of_its_own_by_default
    assert_operator CrateWatch::Client::TIMEOUT, :<=, 60
  end

  def test_the_client_waits_between_requests_to_the_same_service_but_not_before_the_first
    slept = []
    serve(ok("a"), ok("b")) do |base, _requests|
      client = CrateWatch::Client.new(err: StringIO.new, pause: 1, sleeper: -> (seconds) { slept << seconds })
      client.call("#{base}/one")
      assert_empty slept
      client.call("#{base}/two")
    end
    assert_equal [1], slept
  end

  def test_run_reports_what_it_did_on_standard_output
    gem_folder("url", "url", "2.5.8")
    out = StringIO.new
    gh = Gh.new
    code = CrateWatch.run(root: @root, fetch: registry(full_registry), gh:, out:)

    assert_equal 0, code
    assert_equal "created\n", out.string
  end
end
