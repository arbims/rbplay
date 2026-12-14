module Musique
  # Un morceau de la bibliothèque.
  # duration est déjà formatée pour l'affichage ; seconds sert à la barre de progression.
  Track = Struct.new(
    :path, :title, :artist, :album, :duration, :seconds, :video, :audio, :width, :height,
    keyword_init: true
  ) do
    # Construit un morceau à partir du chemin et des métadonnées ffprobe (ou nil).
    # video est vrai seulement s'il y a un vrai flux image, pas une simple pochette.
    def self.from_file(path, metadata)
      tags = metadata ? metadata[:tags] : {}
      seconds = metadata && metadata[:duration]
      video = metadata ? metadata[:video] : Metadata.video_extension?(path)
      new(
        path: path,
        title: tags["title"] || File.basename(path, File.extname(path)),
        artist: tags["artist"] || "—",
        album: tags["album"] || "—",
        duration: Duration.format(seconds),
        seconds: seconds,
        video: video,
        audio: metadata ? metadata[:audio] : !video,
        width: metadata && metadata[:width],
        height: metadata && metadata[:height]
      )
    end

    # Vrai si le texte recherché apparaît dans le titre, l'artiste ou l'album.
    def matches?(query)
      return true if query.empty?

      [title, artist, album].any? { |value| value.downcase.include?(query) }
    end
  end
end
