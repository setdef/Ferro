# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

# The name of a machine that code is compiled for, as Rust and C compilers
# write it: x86_64-unknown-linux-musl to one, x86_64-linux-musl to another.
class FerroStdTriple
  def initialize(name)
    @name = name
  end

  # Whether the C compiler that names +other+ as its machine compiles for
  # this Linux one: the same processor, and the same C library.
  def built_by?(other)
    other.linux? && other.processor == processor && other.libc == libc
  end

  def linux?
    @name.split("-").include?("linux")
  end

  # The processor, by one name where Rust and C compilers have two, as Rust's
  # armv7 is GCC's arm, and its riscv64gc is riscv64.
  def processor
    @name[/\A[^-]+/].to_s.sub(/\Aarm(?!64).*/, "arm").sub(/\Ariscv64.*/, "riscv64").sub(/\Ai\d86\z/, "x86")
  end

  # The C library of a Linux: musl, Android's, or glibc.
  def libc
    %w[musl android].find { |libc| @name.include?(libc) } || "gnu"
  end
end
