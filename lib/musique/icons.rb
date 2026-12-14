module Musique
  # Icônes du thème du bureau (Yaru sur Ubuntu).
  # Les versions symbolic suivent le clair, le sombre et la couleur d'accent.
  module Icons
    NAMES = {
      previous: "media-skip-backward-symbolic",
      next: "media-skip-forward-symbolic",
      play: "media-playback-start-symbolic",
      pause: "media-playback-pause-symbolic",
      stop: "media-playback-stop-symbolic",
      volume_high: "audio-volume-high-symbolic",
      volume_low: "audio-volume-low-symbolic",
      volume_mute: "audio-volume-muted-symbolic",
      add: "list-add-symbolic",
      folder: "folder-open-symbolic",
      remove: "edit-delete-symbolic",
      shuffle: "media-playlist-shuffle-symbolic",
      repeat: "media-playlist-repeat-symbolic",
      repeat_one: "media-playlist-repeat-song-symbolic",
      expand: "view-fullscreen-symbolic",
      restore: "view-restore-symbolic",
      logo: "emblem-music-symbolic"
    }.freeze

    # Image du thème, à la taille demandée.
    def self.image(name, size)
      image = Gtk::Image.new(icon_name: NAMES.fetch(name))
      image.pixel_size = size
      image
    end

    # Bouton plat sans texte, avec une infobulle.
    def self.button(name, tooltip, css_class, size:)
      button = Gtk::Button.new
      button.child = image(name, size)
      button.tooltip_text = tooltip
      button.add_css_class("flat")
      button.add_css_class(css_class)
      button
    end

    # Remplace l'icône d'un bouton (lecture <-> pause, volume).
    def self.set(button, name, size:)
      button.child = image(name, size)
    end
  end
end
