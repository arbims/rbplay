require "fileutils"

module Musique
  # Coupe le tampon PulseAudio de ffmpeg pour que la pause soit immédiate.
  # Le binaire reste connecté : un aller-retour ne relance pas Pulse à chaque clic.
  module PulseGate
    APP = "rbplay"

    # Nom unique : Pulse mémorise la sourdine par nom d'application.
    def self.stream_name
      "#{APP}-#{Process.clock_gettime(Process::CLOCK_MONOTONIC).to_i}-#{rand(10_000)}"
    end

    def self.output_args(name)
      ["-f", "pulse", "-name", name, "-stream_name", name, "default"]
    end

    # true : le son s'arrête tout de suite. false : il reprend.
    def self.hold(muted)
      return false unless start

      @io.puts(muted ? "1" : "0")
      return false unless IO.select([@io], nil, nil, 0.5)

      @io.gets
      true
    rescue IOError, Errno::EPIPE
      stop
      false
    end

    def self.start
      return true if alive?

      bin = compile
      return false unless bin

      @io = IO.popen(bin, "r+")
      @pid = @io.pid
      @io.sync = true
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
      while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
        return false unless IO.select([@io], nil, nil, 0.2)
        return true if @io.gets.to_s.start_with?("ready")
      end
      stop
      false
    rescue Errno::ENOENT, IOError
      stop
      false
    end

    def self.stop
      io = @io
      @io = nil
      @pid = nil
      return unless io && !io.closed?

      io.puts("q")
      io.close
    rescue IOError
      nil
    end

    def self.alive?
      @io && !@io.closed? && @pid && process_alive?(@pid)
    end

    def self.compile
      src = File.join(Musique::ROOT, "ext", "pulse-gate.c")
      bin = File.join(Dir.home, ".cache", "musique", "pulse-gate")
      return bin if File.executable?(bin) && File.mtime(bin) >= File.mtime(src)
      return nil unless File.file?(src)

      FileUtils.mkdir_p(File.dirname(bin))
      compiled = system("gcc", "-O2", "-o", bin, src, "-lpulse", out: File::NULL, err: File::NULL)
      compiled && File.executable?(bin) ? bin : nil
    end

    def self.process_alive?(pid)
      Process.kill(0, pid)
      true
    rescue Errno::ESRCH, Errno::EPERM
      false
    end
    private_class_method :compile, :process_alive?
  end
end
