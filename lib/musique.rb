# Point d'entrée de la bibliothèque.
# Charge les dépendances, puis les modules : modèle, lecture, interface.
require "bundler/setup"
require "gtk4"
require "json"
require "open3"

module Musique
  # Racine du projet, pour retrouver assets/ depuis n'importe quel module.
  ROOT = File.expand_path("..", __dir__)
end

require_relative "musique/duration"
require_relative "musique/track"
require_relative "musique/metadata"
require_relative "musique/library"
require_relative "musique/storage"
require_relative "musique/pulse_gate"
require_relative "musique/artwork"
require_relative "musique/playback"
require_relative "musique/video_playback"
require_relative "musique/player"
require_relative "musique/icons"
require_relative "musique/ui/styles"
require_relative "musique/ui/track_list"
require_relative "musique/ui/player_bar"
require_relative "musique/ui/window"
require_relative "musique/application"

module Musique
  # Démarre l'application GTK et bloque jusqu'à la fermeture de la fenêtre.
  def self.run
    Application.new.run
  end
end
