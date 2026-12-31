# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

# Holds a child Ruby to the memory it uses now plus some room, so that a
# gem's test can make one allocation fail and see what the gem's native
# layer does then: raise NoMemoryError, as Ruby's own allocations do, or end
# the process, as Rust's standard library does when an allocation fails
# (setdef/Ferro#450).
#
# The child limits itself. It makes what it needs first, such as a String
# of tens of MiB, then calls MemoryLimit.hold with the room it leaves for
# the call under test, so the limit counts from what the child holds then,
# whatever Ruby and the gem took to start. A gem's test starts the child
# with MemoryLimit.run.
#
# Each system limits a process's memory its own way, so each has a
# mechanism, and MECHANISM is this system's. The child passes it to
# MemoryLimit.hold, so a test runs on every system with the one that system
# has, and none skips.
module MemoryLimit
  # The folder that holds tasks/, which a child puts on its load path to
  # require this file.
  ROOT = File.expand_path("..", __dir__)

  # Linux's and macOS's limit on the address space a process maps
  # (RLIMIT_AS). A failed mmap or brk past it makes malloc return NULL, so
  # Ruby's allocator raises NoMemoryError and Rust's aborts.
  class AddressSpace
    # +measure+ answers how many bytes of address space the process maps
    # now, as the system reports it.
    def initialize(&measure)
      @measure = measure
    end

    # Limits the process to the address space it maps now plus +room+
    # bytes.
    def hold(room)
      Process.setrlimit(:AS, @measure.call + room)
    end
  end

  # Windows' limit on the memory a process commits: a job object with
  # JOB_OBJECT_LIMIT_PROCESS_MEMORY, which the process puts itself in. A
  # commit past it fails, as running out of the commit limit does, and
  # Ruby's allocator raises NoMemoryError. Windows has no RLIMIT_AS:
  # RubyInstaller's Process.setrlimit raises NotImplementedError. Fiddle
  # reaches kernel32, as no other part of Ruby's standard library does.
  class JobObject
    # The size of PROCESS_MEMORY_COUNTERS, and the offset of PagefileUsage,
    # the bytes the process commits, on 64-bit Windows (psapi.h).
    COUNTERS_SIZE = 72
    COMMITTED_AT = 56

    # The size of JOBOBJECT_EXTENDED_LIMIT_INFORMATION, and the offsets of
    # BasicLimitInformation.LimitFlags and ProcessMemoryLimit, on 64-bit
    # Windows (winnt.h).
    LIMITS_SIZE = 144
    FLAGS_AT = 16
    PROCESS_MEMORY_AT = 112

    # JobObjectExtendedLimitInformation, and JOB_OBJECT_LIMIT_PROCESS_MEMORY
    # (winnt.h).
    EXTENDED_LIMIT_INFORMATION = 9
    LIMIT_PROCESS_MEMORY = 0x100

    # Limits the process to the memory it commits now plus +room+ bytes.
    def hold(room)
      process = kernel32.GetCurrentProcess
      limits = Fiddle::Pointer.malloc(LIMITS_SIZE, Fiddle::RUBY_FREE)
      limits[0, LIMITS_SIZE] = "\0" * LIMITS_SIZE
      limits[FLAGS_AT, 4] = [LIMIT_PROCESS_MEMORY].pack("L<")
      limits[PROCESS_MEMORY_AT, 8] = [committed(process) + room].pack("Q<")
      job = kernel32.CreateJobObjectW(nil, nil)
      check(!job.null?, "CreateJobObjectW")
      check(kernel32.SetInformationJobObject(job, EXTENDED_LIMIT_INFORMATION, limits, LIMITS_SIZE).nonzero?,
        "SetInformationJobObject")
      check(kernel32.AssignProcessToJobObject(job, process).nonzero?, "AssignProcessToJobObject")
    end

    private def committed(process)
      counters = Fiddle::Pointer.malloc(COUNTERS_SIZE, Fiddle::RUBY_FREE)
      counters[0, COUNTERS_SIZE] = [COUNTERS_SIZE].pack("L<").ljust(COUNTERS_SIZE, "\0")
      check(kernel32.K32GetProcessMemoryInfo(process, counters, COUNTERS_SIZE).nonzero?, "K32GetProcessMemoryInfo")
      counters[COMMITTED_AT, 8].unpack1("Q<")
    end

    private def check(succeeded, function)
      raise SystemCallError.new("#{function} failed", kernel32.GetLastError) unless succeeded
    end

    private def kernel32
      @kernel32 ||= begin
        require "fiddle"
        require "fiddle/import"
        Module.new do
          extend Fiddle::Importer

          dlload "kernel32"
          extern "void* GetCurrentProcess()"
          extern "unsigned long GetLastError()"
          extern "int K32GetProcessMemoryInfo(void*, void*, unsigned long)"
          extern "void* CreateJobObjectW(void*, void*)"
          extern "int SetInformationJobObject(void*, int, void*, unsigned long)"
          extern "int AssignProcessToJobObject(void*, void*)"
        end
      end
    end
  end

  # Linux reports the address space a process maps as VmSize, in KiB
  # (proc_pid_status(5)).
  LINUX = AddressSpace.new { Integer(File.read("/proc/self/status")[/^VmSize:\s+(\d+) kB$/, 1]) * 1024 }

  # macOS has no /proc, and ps reports the same as VSZ, in KiB.
  MACOS = AddressSpace.new { Integer(IO.popen(["ps", "-o", "vsz=", "-p", Process.pid.to_s], &:read)) * 1024 }

  WINDOWS = JobObject.new

  # This system's mechanism.
  MECHANISM = case RbConfig::CONFIG["host_os"]
  when /linux/ then LINUX
  when /darwin/ then MACOS
  when /mingw|mswin/ then WINDOWS
  end

  # What the child runs with. glibc's malloc gives a thread of its own a
  # heap of address space. A map of a child (/proc/self/maps, glibc 2.39 and
  # newer) showed 128 MiB of it, unreadable, as the thread first allocated,
  # and 63 MiB of it once the thread was done. A child that measured its
  # memory then and set its limit after had room for the difference, so a
  # copy that should fail fit (setdef/Ferro#492: 4 children of about 2,900,
  # with 6 to 8 of them running at once). With one arena, no thread takes a
  # heap of its own, and each large allocation takes address space from the
  # system. Other systems' allocators ignore the variable.
  CHILD_ENV = { "MALLOC_ARENA_MAX" => "1" }.freeze

  # Limits this process to the memory it uses now plus +room+ bytes, by
  # +mechanism+. Nothing lifts the limit, so a child calls it once, after
  # it has made what it needs.
  def self.hold(room, mechanism = MECHANISM)
    mechanism.hold(room)
  end

  # Runs +script+ in a child Ruby, with ROOT and each of +load_path+ on its
  # load path and +args+ as its ARGV, and returns its output, standard
  # error included, and its Process::Status. A child that runs past +limit+
  # seconds, by the clock, is killed, and the status is +nil+. +env+ adds to
  # CHILD_ENV.
  #
  # The script goes in a file, since Ruby on Windows expands an <tt>-e</tt>
  # argument's wildcards as a shell would (<tt>cmdglob</tt>, Ruby v4.0.10
  # <tt>win32/win32.c:1685-1859</tt>), and a script may hold <tt>*</tt>.
  def self.run(script, *args, load_path: [], env: {}, limit: 30)
    Dir.mktmpdir("ferro-memory-limit") do |dir|
      file = File.join(dir, "child.rb")
      File.binwrite(file, script)
      includes = [ROOT, *load_path].flat_map { |path| ["-I", path] }
      Open3.popen2e(CHILD_ENV.merge(env), RbConfig.ruby, *includes, file, *args.map(&:to_s)) do |input, output, waiter|
        input.close
        reader = Thread.new { output.read }
        return [reader.value, waiter.value] if waiter.join(limit)

        Process.kill(:KILL, waiter.pid)
        waiter.join
        [reader.value, nil]
      end
    end
  end
end
