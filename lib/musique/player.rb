module Musique
  # Choisit le lecteur audio ou vidéo selon le fichier, et garde le volume en passant de l'un à l'autre.
  class Player
    def initialize
      @audio = Playback.new
      @video = VideoPlayback.new
      @backend = @audio
    end

    # Zone d'image, à placer au-dessus de la liste. Cachée pendant un morceau audio.
    def video_widget
      @video.widget
    end

    def on_expand(&block)
      @video.on_expand(&block)
    end

    def show_expanded(expanded)
      @video.show_expanded(expanded)
    end

    def sharpen
      @video.sharpen
    end

    def cue(track, offset)
      @audio.stop
      @video.stop
      @backend = track.video ? @video : @audio
      @backend.cue(track, offset)
    end

    def failed?
      @backend.failed?
    end

    def error_message
      @backend.error_message
    end

    def track
      @backend.track
    end

    def volume
      @backend.volume
    end

    def volume=(level)
      @backend.volume = level
    end

    def muted?
      @backend.muted?
    end

    def toggle_mute
      @backend.toggle_mute
    end

    def apply_volume
      @backend.apply_volume
    end

    def paused?
      @backend.paused?
    end

    def active?
      @backend.active?
    end

    def position
      @backend.position
    end

    # Arrête l'autre lecteur, puis lance +track+ au bon endroit.
    def play(track, offset = 0.0)
      return false unless track

      level = volume
      mute = muted?
      (track.video ? @audio : @video).stop
      @backend = track.video ? @video : @audio
      @backend.prepare_volume(level, mute)
      return true if @backend.play(track, offset)

      @backend = @audio
      false
    end

    def toggle_pause
      @backend.toggle_pause
    end

    def seek(seconds)
      @backend.seek(seconds)
    end

    def stop
      @audio.stop
      @video.stop
    end

    def poll
      @backend.poll
    end
  end
end
