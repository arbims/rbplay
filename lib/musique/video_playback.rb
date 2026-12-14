module Musique
  # Lecture vidéo via ffmpeg.
  # L'image sort en rawvideo sur un tube, le son sur PulseAudio, dans le même processus
  # pour que les deux restent ensemble. La pause gèle ce processus, comme pour l'audio.
  class VideoPlayback
    attr_reader :track, :volume

    def initialize
      @track = nil
      @pid = nil
      @input = nil
      @reader = nil
      @thread = nil
      @offset = 0.0
      @started_at = nil
      @paused = false
      @volume = 100.0
      @muted = false
      @audio_output = false
      @generation = 0
      @latest = nil
      @paint_scheduled = false
      @mutex = Mutex.new
      @failed = false
      @error = +""
      @err_thread = nil
      @frame_w = 1280
      @frame_h = 720
      @source_w = 0
      @source_h = 0
      @padded = true
      build_stage
    end

    # Zone d'image, cachée tant qu'aucune vidéo ne joue.
    def widget
      @stage
    end

    # Clic sur Agrandir. La fenêtre décide du plein écran.
    def on_expand(&block)
      @on_expand = block
    end

    # Bascule l'icône entre Agrandir et Réduire.
    def show_expanded(expanded)
      if expanded
        @stage.add_css_class("expanded")
      else
        @stage.remove_css_class("expanded")
      end
      Icons.set(@expand, expanded ? :restore : :expand, size: 18)
      @expand.tooltip_text = expanded ? "Réduire" : "Agrandir"
    end

    def paused?
      @paused
    end

    def active?
      !@pid.nil?
    end

    def muted?
      @muted
    end

    def volume=(level)
      @volume = level.to_f.clamp(0, 100)
      @muted = false if @volume.positive?
      @volume
    end

    def prepare_volume(level, muted)
      @volume = level.to_f.clamp(0, 100)
      @muted = muted ? true : false
    end

    def toggle_mute
      @muted = !@muted
      apply_volume
      @muted
    end

    # Le filtre volume n'existe que si le fichier a une piste son.
    def apply_volume
      return unless @audio_output && @input && !@input.closed?

      @input.write("c")
      @input.write("all -1 volume #{gain}\n")
    rescue Errno::EPIPE, IOError
      nil
    end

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

    def error_message
      line = @error.to_s.lines.map(&:strip).reject(&:empty?).last.to_s
      line = line.sub(/\A\[[^\]]+\]\s*/, "")
      return "Ce fichier ne peut pas être lu" if line.empty? || line.length > 140

      "Ce fichier ne peut pas être lu : #{line}"
    end

    # Relance le décodage plus grand si la zone d'image a grandi (plein écran).
    def sharpen
      return unless @pid && @track

      width, height, = self.class.fit_frame(@source_w, @source_h, *target_size)
      return if width <= @frame_w + 32 && height <= @frame_h + 32

      was_paused = @paused
      seconds = position
      play(@track, seconds)
      toggle_pause if was_paused
    end

    # Lance +track+ à +offset+ secondes. Montre la zone d'image tout de suite.
    # L'image précédente reste affichée le temps que la nouvelle arrive.
    def play(track, offset = 0.0)
      return false unless track

      stop_process
      @track = track
      @offset = offset.to_f
      @paused = false
      @audio_output = track.audio ? true : false
      @failed = false
      @error = +""
      @stage.visible = true
      @source_w = track.width.to_i
      @source_h = track.height.to_i
      box_w, box_h = target_size
      @frame_w, @frame_h, @padded = self.class.fit_frame(@source_w, @source_h, box_w, box_h)
      @pulse_name = PulseGate.stream_name
      PulseGate.start

      reader, writer = IO.pipe
      frame_reader, frame_writer = IO.pipe
      err_reader, err_writer = IO.pipe
      frame_reader.binmode
      frame_writer.binmode
      begin
        @pid = Process.spawn(
          *command(track, @offset),
          in: reader,
          out: frame_writer,
          err: err_writer
        )
      rescue Errno::ENOENT
        writer&.close
        frame_writer&.close
        frame_reader&.close
        err_reader&.close
        @pid = nil
        @input = nil
        @reader = nil
        @started_at = nil
        @stage.visible = false
        return false
      ensure
        reader&.close unless reader&.closed?
        frame_writer&.close unless frame_writer&.closed?
        err_writer&.close unless err_writer&.closed?
      end
      writer.sync = true
      @input = writer
      @reader = frame_reader
      @started_at = clock
      watch_error(err_reader)
      start_reader(frame_reader, @frame_w, @frame_h)
      true
    end

    def position
      return @offset unless @started_at

      @offset + (clock - @started_at)
    end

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

    # Coupe l'image et le son, et range la zone vidéo.
    def stop
      stop_process
      @offset = 0.0
      @started_at = nil
      @paused = false
      @picture.paintable = nil
      @stage.visible = false
    end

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
      @started_at = nil
      @failed = false
      :finished
    end

    # Tient l'image dans le cadre sans l'agrandir. Le troisième booléen demande
    # de remplir les bandes quand la taille du fichier est inconnue.
    def self.fit_frame(src_w, src_h, box_w, box_h)
      box_w = even(box_w.to_i)
      box_h = even(box_h.to_i)
      box_w = 2 if box_w < 2
      box_h = 2 if box_h < 2
      src_w = src_w.to_i
      src_h = src_h.to_i
      return [box_w, box_h, true] if src_w < 2 || src_h < 2

      scale = [box_w.to_f / src_w, box_h.to_f / src_h, 1.0].min
      width = even((src_w * scale).round).clamp(2, box_w)
      height = even((src_h * scale).round).clamp(2, box_h)
      [width, height, false]
    end

    def self.even(value)
      value - (value % 2)
    end
    private_class_method :even

    private

    # Cadre noir. L'image garde ses proportions à l'intérieur.
    def build_stage
      @picture = Gtk::Picture.new
      @picture.hexpand = true
      @picture.vexpand = true
      @picture.content_fit = :contain
      @picture.can_shrink = true

      @expand = Icons.button(:expand, "Agrandir", "video-expand", size: 18)
      @expand.halign = :end
      @expand.valign = :end
      @expand.margin_end = 12
      @expand.margin_bottom = 12
      @expand.signal_connect("clicked") { @on_expand&.call }

      overlay = Gtk::Overlay.new
      overlay.hexpand = true
      overlay.vexpand = true
      overlay.child = @picture
      overlay.add_overlay(@expand)

      @stage = Gtk::Box.new(:vertical, 0)
      @stage.add_css_class("video-stage")
      @stage.hexpand = true
      @stage.vexpand = true
      @stage.height_request = 300
      @stage.visible = false
      @stage.append(overlay)
    end

    # Chaque image fait exactement @frame_w × @frame_h, sans les bandes noires.
    def command(track, offset)
      args = [
        "ffmpeg",
        "-hide_banner",
        "-loglevel", "error",
        "-nostats",
        "-stdin",
        "-ss", offset.to_s,
        "-re",
        "-i", track.path,
        "-map", "0:v:0",
        "-an",
        "-vf", scale_filter,
        "-f", "rawvideo",
        "pipe:1"
      ]
      if track.audio
        args += [
          "-map", "0:a:0",
          "-vn",
          "-af", "volume=#{gain}",
          *PulseGate.output_args(@pulse_name)
        ]
      end
      args
    end

    # Taille de décodage : celle de la zone visible, plafonnée, sinon 1280×720.
    def target_size
      factor = @stage.scale_factor.to_i
      factor = 1 if factor < 1
      width = @stage.width.to_i * factor
      height = @stage.height.to_i * factor
      width, height = 1280, 720 if width < 640 || height < 360
      if width > 1920
        height = (height * 1920.0 / width).round
        width = 1920
      end
      if height > 1080
        width = (width * 1080.0 / height).round
        height = 1080
      end
      width -= width % 2
      height -= height % 2
      [width.clamp(2, 1920), height.clamp(2, 1080)]
    end

    # Image aux proportions du fichier. Le fond noir du cadre remplace les bandes.
    def scale_filter
      if @padded
        "scale=#{@frame_w}:#{@frame_h}:force_original_aspect_ratio=decrease," \
          "pad=#{@frame_w}:#{@frame_h}:(ow-iw)/2:(oh-ih)/2:black,setsar=1,format=rgb24"
      else
        "scale=#{@frame_w}:#{@frame_h},setsar=1,format=rgb24"
      end
    end

    def gain
      return "0.0000" if @muted || @volume <= 0

      "%.4f" % (@volume / 100.0)
    end

    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    # Lit les images sans bloquer GTK, et n'affiche que la plus récente.
    def watch_error(io)
      @err_thread = Thread.new do
        @error = io.read.to_s
      rescue IOError
        nil
      ensure
        io.close unless io.closed?
      end
    end

    def start_reader(io, width, height)
      frame_bytes = width * height * 3
      buffer = String.new(capacity: frame_bytes)
      buffer.force_encoding(Encoding::ASCII_8BIT)
      generation = @mutex.synchronize { @generation }
      @thread = Thread.new do
        while read_frame(io, buffer, frame_bytes)
          publish(buffer, generation, width, height)
        end
      rescue IOError
        nil
      end
    end

    # Relit dans le même tampon. Une lecture courte est une fin de fichier.
    def read_frame(io, buffer, size)
      buffer.clear
      buffer.force_encoding(Encoding::ASCII_8BIT)
      io.read(size, buffer) or return false

      buffer.bytesize == size
    end

    # Garde une seule image en attente : la suivante écrase la précédente.
    def publish(buffer, generation, width, height)
      schedule = false
      @mutex.synchronize do
        return if generation != @generation

        if @latest
          @latest[0].replace(buffer)
          @latest[1] = width
          @latest[2] = height
        else
          @latest = [buffer.dup, width, height]
        end
        schedule = !@paint_scheduled
        @paint_scheduled = true
      end
      return unless schedule

      GLib::Idle.add do
        current = nil
        still = false
        @mutex.synchronize do
          current = @latest
          still = generation == @generation
          @latest = nil
          @paint_scheduled = false
        end
        paint(*current) if current && still
        false
      end
    end

    def paint(bytes, width, height)
      return unless bytes.bytesize == width * height * 3

      texture = Gdk::MemoryTexture.new(
        width,
        height,
        :r8g8b8,
        GLib::Bytes.new(bytes),
        width * 3
      )
      @picture.paintable = texture
    end

    def close_input
      input = @input
      @input = nil
      return unless input && !input.closed?

      input.close
    rescue IOError
      nil
    end

    # Incrémente la génération pour qu'une image en retard ne s'affiche plus.
    def stop_process
      @mutex.synchronize { @generation += 1 }
      pid = @pid
      @pid = nil
      @started_at = nil
      reader = @reader
      @reader = nil
      thread = @thread
      @thread = nil
      close_input
      return unless pid || reader || thread

      PulseGate.hold(true) if pid
      begin
        Process.kill("CONT", pid) if pid && @paused
        Process.kill("KILL", pid) if pid
      rescue Errno::ESRCH
        nil
      end
      begin
        reader.close if reader && !reader.closed?
      rescue IOError
        nil
      end
      if pid
        begin
          Process.wait(pid)
        rescue Errno::ECHILD
          nil
        end
      end
      thread&.join(1)
      @err_thread&.join(0.3)
      @err_thread = nil
      @paused = false
      @failed = false
    end
  end
end
