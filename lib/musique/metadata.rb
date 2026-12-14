module Musique
  # Lecture des tags et de la durée via ffprobe.
  module Metadata
    AUDIO_GLOBS = %w[*.mp3 *.wav *.ogg *.flac *.m4a *.aac *.opus].freeze
    VIDEO_GLOBS = %w[*.mp4 *.m4v *.mkv *.webm *.mov *.avi *.mpeg *.mpg *.wmv *.flv *.ts *.m2ts *.ogv].freeze

    # Vrai si le fichier a une extension audio connue.
    def self.audio?(path)
      AUDIO_GLOBS.any? { |glob| File.fnmatch(glob, File.basename(path), File::FNM_CASEFOLD) }
    end

    # Vrai si l'extension est celle d'un conteneur vidéo.
    def self.video_extension?(path)
      VIDEO_GLOBS.any? { |glob| File.fnmatch(glob, File.basename(path), File::FNM_CASEFOLD) }
    end

    # Audio ou vidéo : ce que le sélecteur et le glisser-déposer acceptent.
    def self.media?(path)
      audio?(path) || video_extension?(path)
    end

    # Retourne { tags:, duration:, video:, audio: } ou nil si ffprobe est absent ou si le fichier est illisible.
    # Une pochette intégrée (attached_pic) ne compte pas comme une vidéo.
    def self.read(path)
      stdout, _stderr, status = Open3.capture3(
        "ffprobe",
        "-v", "error",
        "-show_entries", "format=duration:format_tags=title,artist,album:" \
          "stream=codec_type,width,height,sample_aspect_ratio:stream_tags=rotate:" \
          "stream_disposition:stream_side_data=rotation",
        "-of", "json",
        path
      )
      return nil unless status.success?

      data = JSON.parse(stdout)
      format = data.fetch("format", {})
      streams = data.fetch("streams", [])
      tags = (format["tags"] || {}).transform_keys(&:downcase)
      width, height = frame_dimensions(streams.find { |stream| stream["codec_type"] == "video" })
      {
        tags: tags,
        duration: Float(format["duration"], exception: false),
        video: streams.any? { |stream| real_video?(stream) },
        audio: streams.any? { |stream| stream["codec_type"] == "audio" },
        width: width,
        height: height
      }
    rescue Errno::ENOENT, JSON::ParserError
      nil
    end

    # Plusieurs ffprobe à la fois. L'ajout d'un dossier n'attend plus chaque fichier à la suite.
    def self.read_many(paths)
      list = paths.to_a
      return {} if list.empty?

      queue = Queue.new
      list.each { |path| queue << path }
      workers = [4, list.length].min
      workers.times { queue << nil }
      found = {}
      mutex = Mutex.new
      threads = Array.new(workers) do
        Thread.new do
          while (path = queue.pop)
            metadata = begin
              read(path)
            rescue StandardError
              nil
            end
            mutex.synchronize { found[path] = metadata }
          end
        end
      end
      threads.each(&:join)
      found
    end

    # Vrai pour un vrai flux vidéo. Les pochettes des fichiers audio sont ignorées.
    def self.real_video?(stream)
      stream["codec_type"] == "video" && stream.dig("disposition", "attached_pic").to_i.zero?
    end

    # Taille affichée : pixels carrés, après le rapport d'aspect et une rotation de 90°.
    def self.frame_dimensions(stream)
      return [nil, nil] unless stream.is_a?(Hash)

      width = stream["width"].to_i
      height = stream["height"].to_i
      return [nil, nil] if width < 2 || height < 2

      num, den = stream["sample_aspect_ratio"].to_s.split(":", 2)
      if num.to_i.positive? && den.to_i.positive?
        width = (width.to_f * num.to_i / den.to_i).round
      end
      width, height = height, width if quarter_turn?(stream)
      [width, height]
    end

    def self.quarter_turn?(stream)
      angle = stream.dig("tags", "rotate").to_f
      list = stream["side_data_list"]
      if list.is_a?(Array)
        item = list.find { |entry| entry.is_a?(Hash) && entry.key?("rotation") }
        angle = item["rotation"].to_f if item
      end
      (angle.abs.round % 180) == 90
    end
    private_class_method :real_video?, :frame_dimensions, :quarter_turn?
  end
end
