# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT
#++

# A path that rfd's FileHandle#read can open, whose bytes arrive only
# when the test calls #release, so a test controls exactly when rfd's
# future finishes. Unix makes it a FIFO, which blocks the reader's open
# until a writer comes; Windows has no FIFO, so it makes a named pipe,
# which blocks the reader's read until the server writes.
class BlockingSource
  # A source for the platform the extension was built for, +dir+ being a
  # folder the test removes afterward.
  def self.for(platform, dir)
    (platform == :windows) ? NamedPipe.new : Fifo.new(dir)
  end

  # What a FIFO calls its path.
  attr_reader :path

  # Ends the source; the folder of a FIFO is the test's to remove.
  def close
  end

  # A FIFO in +dir+. #release opens it for writing, which waits for the
  # reader's open.
  class Fifo < BlockingSource
    def initialize(dir)
      super()
      @path = File.join(dir, "fifo")
      File.mkfifo(@path)
    end

    # Writes +bytes+ once a reader has the FIFO open.
    def release(bytes)
      File.write(@path, bytes)
    end
  end

  # A Windows named pipe that sends bytes. Its path, <tt>\\.\pipe\name</tt>,
  # opens like a file once the server end exists, and a read from it
  # waits for the server to write. The pipe is overlapped, so
  # #initialize starts ConnectNamedPipe, which waits for the reader,
  # without blocking; #release waits for the reader, writes, and waits
  # again until the reader has the bytes.
  class NamedPipe < BlockingSource
    # CreateNamedPipeW's open mode: the server only writes, and its calls
    # may overlap.
    OPEN_MODE = 0x00000002 | 0x40000000
    INVALID_HANDLE_VALUE = -1
    PIPE_BUFFER = 4096
    # sizeof(OVERLAPPED) on 64-bit Windows, and the offset of its hEvent.
    OVERLAPPED_SIZE = 32
    EVENT_OFFSET = 24

    TYPES = {
      "CreateNamedPipeW" => [[:voidp, :int, :int, :int, :int, :int, :int, :voidp], :intptr],
      "CreateEventW" => [[:voidp, :int, :int, :voidp], :intptr],
      "ConnectNamedPipe" => [[:intptr, :voidp], :int],
      "WriteFile" => [[:intptr, :voidp, :int, :voidp, :voidp], :int],
      "GetOverlappedResult" => [[:intptr, :voidp, :voidp, :int], :int],
      "FlushFileBuffers" => [[:intptr], :int],
      "CancelIoEx" => [[:intptr, :voidp], :int],
      "CloseHandle" => [[:intptr], :int],
    }.freeze

    def initialize
      super
      require "fiddle"
      require "securerandom"
      @path = "\\\\.\\pipe\\ferro-rfd-#{Process.pid}-#{SecureRandom.hex(4)}"
      @handle = call("CreateNamedPipeW", "#{@path}\0".encode("UTF-16LE"), OPEN_MODE, 0, 1, PIPE_BUFFER, PIPE_BUFFER, 0,
        nil)
      raise "CreateNamedPipeW failed for #{@path}" if @handle == INVALID_HANDLE_VALUE

      @connect = overlapped
      @connected = false
      call("ConnectNamedPipe", @handle, @connect)
    end

    # Waits for a reader to connect, sends +bytes+, waits until the
    # reader has taken them, and closes the server end, which the reader
    # sees as the end of the file (ERROR_BROKEN_PIPE). DisconnectNamedPipe
    # fails the reader's next read instead, with ERROR_PIPE_NOT_CONNECTED,
    # which rfd unwraps.
    def release(bytes)
      finish(@connect)
      @connected = true
      write = overlapped
      call("WriteFile", @handle, bytes, bytes.bytesize, nil, write)
      finish(write)
      call("FlushFileBuffers", @handle)
      close
    end

    # A reader that never came leaves ConnectNamedPipe pending, which is
    # cancelled before the handle closes.
    def close
      return if @closed

      @closed = true
      call("CancelIoEx", @handle, @connect) unless @connected
      call("CloseHandle", @handle)
    end

    # An OVERLAPPED whose event the operation sets when it ends.
    private def overlapped
      structure = Fiddle::Pointer.malloc(OVERLAPPED_SIZE, Fiddle::RUBY_FREE)
      structure[0, OVERLAPPED_SIZE] = "\0".b * OVERLAPPED_SIZE
      event = call("CreateEventW", nil, 1, 0, nil)
      structure[EVENT_OFFSET, 8] = [event].pack("J")
      structure
    end

    # Waits until the overlapped operation +structure+ has ended. Fiddle
    # runs the call without the GVL, so other threads run meanwhile.
    private def finish(structure)
      transferred = Fiddle::Pointer.malloc(Fiddle::SIZEOF_INT, Fiddle::RUBY_FREE)
      call("GetOverlappedResult", @handle, structure, transferred, 1)
    end

    # Calls kernel32's +name+ with +values+.
    private def call(name, *values)
      @kernel32 ||= Fiddle.dlopen("kernel32.dll")
      arguments, result = TYPES.fetch(name)
      Fiddle::Function.new(@kernel32[name], arguments.map { |type| fiddle_type(type) }, fiddle_type(result))
        .call(*values)
    end

    private def fiddle_type(name)
      { voidp: Fiddle::TYPE_VOIDP, int: Fiddle::TYPE_INT, intptr: Fiddle::TYPE_INTPTR_T }.fetch(name)
    end
  end
end
