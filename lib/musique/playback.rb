module Musique
  # Lecture audio via ffmpeg, envoyée à PulseAudio.
  # La pause gèle le processus (SIGSTOP) pour que la position ne dérive pas.
  # Le volume part sur l'entrée standard d'ffmpeg, sans relancer le morceau.
  class Playback
    attr_reader :track, :volume

    def initialize
      @track = nil
      @pid = nil
      @input = nil
      @offset = 0.0
      @started_at = nil
      @paused = false
      @volume = 100.0
      @muted = false
      @failed = false
      @error = +""
      @err_thread = nil
    end

    # Vrai pendant une pause : le processus existe encore, mais il est gelé.
    def paused?
      @paused
    end

    # Vrai tant que ffmpeg tourne, y compris en pause.
    def active?
      !@pid.nil?
    end

    # Vrai quand le haut-parleur est coupé. Le curseur de volume ne bouge pas.
    def muted?
      @muted
    end

    # Mémorise un niveau de 0 à 100. Un niveau audible réactive le son.
    def volume=(level)
      @volume = level.to_f.clamp(0, 100)
      @muted = false if @volume.positive?
      @volume
    end

    # Reprend niveau et sourdine tels quels, avant de lancer un morceau.
    def prepare_volume(level, muted)
      @volume = level.to_f.clamp(0, 100)
      @muted = muted ? true : false
    end

    # Coupe ou rétablit le son sans changer la position du curseur.
    def toggle_mute
      @muted = !@muted
      apply_volume
      @muted
    end

    # Envoie le niveau courant au filtre volume d'ffmpeg, s'il joue.
    def apply_volume
      return unless @input && !@input.closed?

      @input.write("c")
      @input.write("all -1 volume #{gain}\n")
    rescue Errno::EPIPE, IOError
      nil
    end

    # Prépare un morceau sans le lancer, pour reprendre plus tard à +offset+.
    def cue(track, offset)
      stop_process
      @track = track
      @offset = offset.to_f
      @started_at = nil
      @paused = false
      @failed = false
    end

    def failed?
      @failed
    end

    # Dernière ligne utile de ffmpeg, ou une phrase fixe.
    def error_message
      line = @error.to_s.lines.map(&:strip).reject(&:empty?).last.to_s
      line = line.sub(/\A\[[^\]]+\]\s*/, "")
      return "Ce fichier ne peut pas être lu" if line.empty? || line.length > 140

      "Ce fichier ne peut pas être lu : #{line}"
    end

    # Lance +track+ à +offset+ secondes et coupe la lecture précédente.
    # Retourne false si la commande ffmpeg est introuvable.
    def play(track, offset = 0.0)
      return false unless track

      stop_process
      @track = track
      @offset = offset.to_f
      @paused = false
      @failed = false
      @error = +""
      @pulse_name = PulseGate.stream_name
      PulseGate.start
      reader, writer = IO.pipe
      err_reader, err_writer = IO.pipe
      begin
        @pid = Process.spawn(
          *command(track, @offset),
          in: reader,
          out: File::NULL,
          err: err_writer
        )
      rescue Errno::ENOENT
        writer&.close
        err_reader&.close
        @pid = nil
        @input = nil
        @started_at = nil
        return false
      ensure
        reader&.close unless reader&.closed?
        err_writer&.close unless err_writer&.closed?
      end
      writer.sync = true
      @input = writer
      @started_at = clock
      watch_error(err_reader)
      true
    end

    # Secondes écoulées depuis le début du morceau. Figée pendant la pause.
    def position
      return @offset unless @started_at

      @offset + (clock - @started_at)
    end

    # Met en pause ou reprend le processus en cours.
    def toggle_pause
      return false unless @pid

      if @paused
        Process.kill("CONT", @pid)
        PulseGate.hold(false)
        @started_at = clock
        @paused = false
      else
        @offset = position
        @started_at = nil
        PulseGate.hold(true)
        Process.kill("STOP", @pid)
        @paused = true
      end
      true
    rescue Errno::ESRCH
      false
    end

    # Déplace la lecture à +seconds+.
    # Si un morceau joue, ffmpeg est relancé à cet instant (la pause est conservée).
    def seek(seconds)
      return unless @track && @track.seconds.to_f.positive?

      seconds = seconds.clamp(0, @track.seconds.to_f)
      if @pid
        was_paused = @paused
        play(@track, seconds)
        toggle_pause if was_paused
      else
        @offset = seconds
        @started_at = nil
      end
      seconds
    end

    # Coupe le son et remet la position à zéro. Le morceau courant reste affiché.
    def stop
      stop_process
      @offset = 0.0
      @started_at = nil
      @paused = false
    end

    # :idle s'il n'y a rien à lire, :running pendant la lecture, :finished quand ffmpeg se termine.
    def poll
      return :idle unless @pid

      pid, status = Process.waitpid2(@pid, Process::WNOHANG)
      return :running unless pid

      @pid = nil
      @started_at = nil
      close_input
      @err_thread&.join(0.3)
      @err_thread = nil
      @failed = !status.success?
      :finished
    rescue Errno::ECHILD
      @pid = nil
      @failed = false
      :finished
    end

    private

    # ffmpeg lit le fichier en temps réel et sort sur la sortie PulseAudio par défaut.
    def command(track, offset)
      [
        "ffmpeg",
        "-hide_banner",
        "-loglevel", "error",
        "-nostats",
        "-stdin",
        "-ss", offset.to_s,
        "-re",
        "-i", track.path,
        "-vn",
        "-af", "volume=#{gain}",
        *PulseGate.output_args(@pulse_name)
      ]
    end

    # Gain linéaire du filtre : 0 silence, 1 niveau d'origine.
    def gain
      return "0.0000" if @muted || @volume <= 0

      "%.4f" % (@volume / 100.0)
    end

    # Heure monotone, insensible aux changements de l'horloge système.
    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # Ferme le canal de commandes pour ne plus écrire dans un ffmpeg arrêté.
    def close_input
      input = @input
      @input = nil
      return unless input && !input.closed?

      input.close
    rescue IOError
      nil
    end

    # Garde le texte d'erreur de ffmpeg.
    def watch_error(io)
      @err_thread = Thread.new do
        @error = io.read.to_s
      rescue IOError
        nil
      ensure
        io.close unless io.closed?
      end
    end

    # Termine ffmpeg tout de suite, après avoir coupé le tampon déjà envoyé.
    def stop_process
      pid = @pid
      @pid = nil
      close_input
      return unless pid

      PulseGate.hold(true)
      begin
        Process.kill("CONT", pid) if @paused
        Process.kill("KILL", pid)
      rescue Errno::ESRCH
        nil
      end
      begin
        Process.wait(pid)
      rescue Errno::ECHILD
        nil
      end
      @err_thread&.join(0.3)
      @err_thread = nil
      @paused = false
      @failed = false
    end
  end
end
