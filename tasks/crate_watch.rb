# frozen_string_literal: true

require "json"
require "net/http"
require "open3"
require "openssl"
require "rubygems/package"
require "stringio"
require "uri"
require "zlib"

# Finds each crate whose latest stable release is newer than the
# version a gem pins, and keeps one GitHub issue that lists them
# (docs/contributors/design/repository.md, "Watching the crates", and
# .github/workflows/crate-watch.yml, which runs this daily).
#
# Every gem binds its crate's latest release, and nothing else tells
# Ferro that one came out. The crates watched are each gem's bound crate,
# the package in its Cargo.lock whose name matches the gem's folder
# (+notify-rust+ for <tt>gems/notify_rust</tt>), and magnus and rb-sys, whose patched copy
# and compiled helpers return Ruby 4.1's 64-bit lengths as C +long+
# (docs/contributors/design/repository.md, "magnus and rb-sys on Ruby
# 4.1"). For those two, the report also reads the latest release's source,
# so the issue shows when the patch could go.
#
# ferro-std's crate, std, comes with rustc rather than from crates.io, so
# no Cargo.lock lists it: its pin is the rustc that mise.toml pins, and its
# latest release the one in Rust's stable channel.
#
# Nothing here writes to the repository; the watch writes to one issue. A
# failed request raises Failure and changes nothing, so an outage never
# closes the issue.
class CrateWatch
  # The title that finds the issue, exactly.
  TITLE = "Crates with a release newer than a gem's pin"

  # Where crates.io's API lists crates.
  API = "https://crates.io/api/v1/crates"

  # The crate that comes with rustc, and the gem folder that binds it.
  STD = "std"

  # The manifest of Rust's stable channel, which rustup installs from.
  RUST_MANIFEST = "https://static.rust-lang.org/dist/channel-rust-stable.toml"

  # The crates every gem links to talk to Ruby (PinCheck::CRATES), whose
  # sources the report reads.
  RUBY_LIBRARIES = %w[magnus rb-sys].freeze

  # The files of each Ruby library's release the report reads.
  WATCHED = {
    "magnus" => %w[src/r_string.rs src/r_array.rs],
    "rb-sys" => %w[src/stable_api/compiled.c src/stable_api/ruby_4_1.rs],
  }.freeze

  # Raised when the watch cannot tell: a request failed, or a file or an
  # answer is not what it expects. The message says which.
  class Failure < StandardError; end

  # A crate a gem pins. +gem+ is the gem's short name.
  Pin = Data.define(:gem, :crate, :version)

  # A gem that pins a crate older than its latest release.
  Row = Data.define(:crate, :gem, :pinned, :latest)

  # What the watch found: the +rows+ behind, and +notes+, each a title and
  # the lines of what the source of a release says.
  Report = Data.define(:rows, :notes) do
    # Whether any gem pins a crate older than its latest release.
    def behind?
      rows.any?
    end

    # The issue's body, as Markdown. The same findings give the same body,
    # so the issue is rewritten only when something changed.
    def body
      table = rows.map { |row| "| #{row.crate} | #{row.gem} | #{row.pinned} | #{row.latest} |" }
      [
        "Each crate below has a stable release newer than the version a gem pins: on crates.io, " \
          "its `max_stable_version`, against the version in the gem's `Cargo.lock`, which for " \
          "magnus is the copy the gem vendors. `std` comes with rustc, so for it, the rustc in " \
          "Rust's stable channel is compared with the one `mise.toml` pins. The crate watch " \
          "(`.github/workflows/crate-watch.yml`) keeps this issue and closes it when nothing is behind.",
        ["| Crate | Gem | Pinned | Latest |", "| - | - | - | - |", *table].join("\n"),
        *notes.map { |title, lines| ["### #{title}", lines.map { |line| "- #{line}" }.join("\n")].join("\n\n") },
      ].join("\n\n") << "\n"
    end
  end

  # Asks a web server for a page. Every request is announced on standard
  # error first and has a time limit (CONTRIBUTING.md, "Security"); the
  # requests wait between one another, as crates.io asks of its clients, and
  # say whose they are, which crates.io requires.
  class Client
    # The seconds one connection, write, or read may take.
    TIMEOUT = 30

    # How many redirects a request follows: crates.io sends a download to
    # its static host.
    REDIRECTS = 3

    # Who is asking.
    USER_AGENT = "ferro-crate-watch (https://github.com/setdef/Ferro)"

    # [err] Where each request is announced.
    # [pause] The seconds between one request and the next.
    # [timeout] The seconds each connection, write, and read may take.
    # [sleeper] Waits the seconds it is given. Tests pass a recorder.
    def initialize(err: $stderr, pause: 1, timeout: TIMEOUT, sleeper: Kernel.method(:sleep))
      @err = err
      @pause = pause
      @timeout = timeout
      @sleeper = sleeper
      @asked = false
    end

    # The body of +url+'s page, after any redirects. Raises Failure for an
    # answer that is not a success, for a request that fails or runs out of
    # time, and for more redirects than REDIRECTS.
    def call(url)
      @sleeper.call(@pause) if @asked && @pause.positive?
      @asked = true
      (REDIRECTS + 1).times do
        response = get(url)
        case response
        when Net::HTTPSuccess then return response.body
        when Net::HTTPRedirection then url = URI.join(url, response["location"]).to_s
        else raise Failure, "#{url} answered #{response.code}"
        end
      end
      raise Failure, "#{url} sent more than #{REDIRECTS} redirects"
    end

    private def get(url)
      @err.puts("Asking #{url}")
      uri = URI(url)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: @timeout,
        read_timeout: @timeout, write_timeout: @timeout) do |http|
        http.get(uri.request_uri, "User-Agent" => USER_AGENT)
      end
    rescue Timeout::Error, SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
      raise Failure, "#{url} failed: #{e.class}: #{e.message}"
    end
  end

  # Runs GitHub's command line, which reads its token from the environment.
  class Gh
    # [runner] Runs a command from an argument list and standard input, as
    #   Open3.capture3 does. Tests pass a stand-in.
    def initialize(runner: Open3.method(:capture3))
      @runner = runner
    end

    # What <tt>gh *argv</tt> prints, given +stdin+ to read. Raises Failure
    # with gh's message when it fails.
    def call(*argv, stdin: nil)
      out, err, status = @runner.call("gh", *argv, stdin_data: stdin.to_s)
      raise Failure, "gh #{argv.first(2).join(' ')} failed: #{err.strip}" unless status.success?

      out
    end
  end

  # Keeps the one issue the watch owns, found by its exact title among the
  # open issues, so it makes no second one while one is open.
  class Tracker
    # [gh] Runs gh, as Gh does.
    def initialize(gh:)
      @gh = gh
    end

    # Makes the issue say +report+, and returns what it did: +:created+,
    # +:edited+, +:closed+, or +:unchanged+. A report with nothing behind
    # closes the issue when one is open and does nothing else.
    def sync(report)
      issue = open_issue
      if report.behind?
        write(issue, report.body)
      elsif issue
        @gh.call("issue", "close", issue.fetch("number").to_s, "--comment", "No crate is behind a gem's pin now.")
        :closed
      else
        :unchanged
      end
    end

    private def write(issue, body)
      if issue.nil?
        @gh.call("issue", "create", "--title", TITLE, "--body-file", "-", stdin: body)
        :created
      elsif issue["body"] == body
        :unchanged
      else
        @gh.call("issue", "edit", issue.fetch("number").to_s, "--body-file", "-", stdin: body)
        :edited
      end
    end

    private def open_issue
      issues = JSON.parse(@gh.call("issue", "list", "--state", "open", "--json", "number,title,body", "--limit", "1000"))
      issues.find { |issue| issue["title"] == TITLE }
    end
  end

  # Every gem's pins under +root+: the crate it binds, magnus, and rb-sys.
  # The bound crate is std for the gem of that name, at the rustc mise.toml
  # pins, and for every other gem the package in its Cargo.lock whose name
  # matches the gem's folder, which is the gem's short name (FerroGem), with
  # hyphens as underscores: +global-hotkey+ for +global_hotkey+. Raises
  # Failure for a lockfile without that crate, and for a mise.toml without
  # a rust pin.
  def self.pins(root)
    Dir[File.join(root, "gems", "*", "Cargo.lock")].flat_map do |lockfile|
      short = File.basename(File.dirname(lockfile))
      locked = packages(File.read(lockfile))
      bound = (short == STD) ? [STD, pinned_rustc(root)] : locked_crate(short, locked)

      [bound, *locked.select { |name, _| RUBY_LIBRARIES.include?(name) }].uniq.map do |crate, version|
        Pin.new(gem: short, crate:, version:)
      end
    end
  end

  # The name and newest version of the package among +locked+ that the gem
  # +short+ binds.
  private_class_method def self.locked_crate(short, locked)
    locked.select { |name, _| name.tr("-", "_") == short }.max_by { |_, version| Gem::Version.new(version) } ||
      raise(Failure, "gems/#{short}/Cargo.lock locks no crate named like #{short}")
  end

  private_class_method def self.pinned_rustc(root)
    File.read(File.join(root, "mise.toml"))[/^rust = "([^"]+)"$/, 1] ||
      raise(Failure, "mise.toml has no rust pin")
  end

  # The name and version of each package in a Cargo.lock's text.
  def self.packages(lock)
    lock.split(/^\[\[package\]\]$/).filter_map do |block|
      name = block[/^name = "([^"]+)"$/, 1]
      version = block[/^version = "([^"]+)"$/, 1]
      [name, version] if name && version
    end
  end

  # Reads the pins under +root+ and each crate's latest release with +fetch+
  # (a Client, or anything that answers a URL with its body), and acts on
  # the issue through +gh+. Prints what it did to +out+ and returns the
  # exit status.
  def self.run(root:, fetch:, gh:, out: $stdout)
    action = Tracker.new(gh:).sync(new(root:, fetch:).report)
    out.puts(action)
    0
  end

  # [root] The repository root.
  # [fetch] Answers a URL with its body: a Client in the workflow, a table
  #   in tests.
  def initialize(root:, fetch:)
    @pins = self.class.pins(root)
    @fetch = fetch
  end

  # The Report: each pin behind its crate's latest release, and, for each
  # Ruby library that is behind, what its latest release's source says.
  def report
    latest = @pins.map(&:crate).uniq.to_h { |crate| [crate, latest_version(crate)] }
    rows = @pins.filter_map do |pin|
      next unless Gem::Version.new(pin.version) < Gem::Version.new(latest.fetch(pin.crate))

      Row.new(crate: pin.crate, gem: "ferro-#{pin.gem}", pinned: pin.version, latest: latest.fetch(pin.crate))
    end
    Report.new(rows: rows.sort_by { |row| [row.crate, row.gem] }, notes: notes(rows.map(&:crate).uniq, latest))
  end

  private def latest_version(crate)
    (crate == STD) ? latest_rustc : latest_on_crates_io(crate)
  end

  private def latest_rustc
    @fetch.call(RUST_MANIFEST)[/^\[pkg\.rustc\]\nversion = "([^" ]+)/, 1] ||
      raise(Failure, "#{RUST_MANIFEST} has no rustc version")
  end

  private def latest_on_crates_io(crate)
    stable = JSON.parse(@fetch.call("#{API}/#{crate}")).dig("crate", "max_stable_version")
    raise Failure, "crates.io lists no stable release of #{crate}" unless stable.is_a?(String)

    stable
  end

  private def notes(behind, latest)
    RUBY_LIBRARIES.select { |crate| behind.include?(crate) }.map do |crate|
      version = latest.fetch(crate)
      files = source_files(crate, version)
      lines = (crate == "rb-sys") ? rb_sys_lines(files) : magnus_lines(files)
      ["#{crate} #{version}, in its source", lines]
    end
  end

  # The files of WATCHED[crate] that the release's .crate file holds, by
  # path within the crate.
  private def source_files(crate, version)
    prefix = "#{crate}-#{version}/"
    found = {}
    Zlib::GzipReader.wrap(StringIO.new(@fetch.call("#{API}/#{crate}/#{version}/download"))) do |gz|
      Gem::Package::TarReader.new(gz).each do |entry|
        path = entry.full_name.delete_prefix(prefix)
        found[path] = entry.read.dup.force_encoding(Encoding::UTF_8) if entry.file? && WATCHED.fetch(crate).include?(path)
      end
    end
    found
  end

  private def rb_sys_lines(files)
    compiled = "src/stable_api/compiled.c"
    ruby_4_1 = "src/stable_api/ruby_4_1.rs"
    [
      rstring_len_line(compiled, files[compiled]),
      "`#{ruby_4_1}` #{files.key?(ruby_4_1) ? 'exists' : 'does not exist'}",
      "The patched copy of magnus can go when rb-sys no longer returns these lengths as `long` " \
        "(docs/contributors/design/repository.md, \"magnus and rb-sys on Ruby 4.1\").",
    ]
  end

  private def rstring_len_line(path, text)
    return "`#{path}` is not in the crate" unless text

    type = text[/^([A-Za-z_][\w ]*?)\s+\**impl_rstring_len\s*\(/, 1]
    type ? "`impl_rstring_len` in `#{path}` returns `#{type}`" : "`#{path}` has no `impl_rstring_len`"
  end

  private def magnus_lines(files)
    lines = { "src/r_string.rs" => "RSTRING_LEN", "src/r_array.rs" => "RARRAY_LEN" }.map do |path, macro|
      text = files[path]
      next "`#{path}` is not in the crate" unless text

      calls = text.lines.reject { |line| line.lstrip.start_with?("//") }.join.match?(/\b#{macro}\b/)
      "`#{path}` #{calls ? 'still calls' : 'no longer calls'} `#{macro}`"
    end
    [
      *lines,
      "The patched copy of magnus can go when magnus no longer reads these lengths as `long` " \
        "(docs/contributors/design/repository.md, \"magnus and rb-sys on Ruby 4.1\").",
]
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    exit CrateWatch.run(root: File.expand_path("..", __dir__), fetch: CrateWatch::Client.new, gh: CrateWatch::Gh.new)
  rescue CrateWatch::Failure => e
    warn(e.message)
    exit 1
  end
end
