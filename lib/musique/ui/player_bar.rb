module Musique
  module UI
    # Barre du bas : temps, curseur, transport, et volume.
    class PlayerBar
      attr_reader :seeking

      def initialize
        @seeking = false
        @on_previous = nil
        @on_play_pause = nil
        @on_stop = nil
        @on_next = nil
        @on_seek = nil
        @on_volume = nil
        @on_mute = nil
        @on_shuffle = nil
        @on_repeat = nil
        build
      end

      # Conteneur à placer en bas de la fenêtre.
      def widget
        @root
      end

      # Clic sur le saut vers le morceau précédent.
      def on_previous(&block)
        @on_previous = block
      end

      # Clic sur le bouton central : lire, mettre en pause ou reprendre.
      def on_play_pause(&block)
        @on_play_pause = block
      end

      # Clic sur stop.
      def on_stop(&block)
        @on_stop = block
      end

      # Clic sur le saut vers le morceau suivant.
      def on_next(&block)
        @on_next = block
      end

      # Appelé quand l'utilisateur déplace le curseur de lecture. Reçoit la position en secondes.
      def on_seek(&block)
        @on_seek = block
      end

      # Curseur de volume, de 0 à 100.
      def on_volume(&block)
        @on_volume = block
      end

      # Clic sur le haut-parleur : coupe ou rétablit le son.
      def on_mute(&block)
        @on_mute = block
      end

      # Active ou coupe la lecture aléatoire.
      def on_shuffle(&block)
        @on_shuffle = block
      end

      # Fait tourner le mode de répétition.
      def on_repeat(&block)
        @on_repeat = block
      end

      # Affiche le titre, l'artiste et la lettre de couverture du morceau courant.
      def show_track(track)
        @current_artist = track ? track.artist : nil
        @shown_path = track&.path
        @title.label = track ? track.title : "Aucun morceau"
        @mark.label = monogram(track)
        show_art(nil)
        refresh_subtitle
        load_art(track) if track
      end

      # Affiche la pochette, ou revient à la lettre.
      def show_art(path)
        if path && File.file?(path)
          @art.filename = path
          @art.visible = true
          @mark.visible = false
        else
          @art.visible = false
          @mark.visible = true
        end
      end

      # Prépare le curseur pour la durée du morceau. Désactivé si elle est inconnue.
      def show_duration(seconds)
        total = seconds.to_f
        @scale.sensitive = total.positive?
        @scale.set_range(0, [total, 1].max)
        @total.label = Duration.format(total.positive? ? total : nil)
      end

      # Met à jour le temps écoulé. Ignore le curseur pendant un glisser utilisateur.
      def show_position(seconds)
        @elapsed.label = Duration.format(seconds)
        return if @seeking

        @scale.value = seconds
      end

      # Met à jour l'icône du haut-parleur et le pourcentage affiché.
      def show_volume(level, muted:)
        icon = if muted || level <= 0
          :volume_mute
        elsif level < 45
          :volume_low
        else
          :volume_high
        end
        Icons.set(@mute, icon, size: 20)
        @mute.tooltip_text = muted ? "Réactiver le son" : "Couper le son"
        @volume_label.label = muted ? "0" : level.round.to_s
        @volume_scale.tooltip_text = muted ? "Son coupé" : "Volume #{level.round} %"
      end

      # Marque le bouton aléatoire quand il est actif.
      def show_shuffle(active)
        toggle_button(@shuffle, active)
        @shuffle.tooltip_text = active ? "Lecture aléatoire activée" : "Lecture aléatoire"
      end

      # Affiche répétition désactivée, liste entière, ou morceau en cours.
      def show_repeat(mode)
        Icons.set(@repeat, mode == :one ? :repeat_one : :repeat, size: 18)
        toggle_button(@repeat, mode != :off)
        @repeat.tooltip_text = {
          off: "Répéter",
          all: "Répéter la liste",
          one: "Répéter ce morceau"
        }.fetch(mode)
      end

      # Bascule l'icône centrale : triangle pour lire, deux barres pour la pause.
      def show_playback(state)
        playing = state == :playing
        Icons.set(@play, playing ? :pause : :play, size: 24)
        @play.tooltip_text = playing ? "Pause" : "Lire"
      end

      # Texte d'état, affiché sous le titre (Prêt, Lecture en cours, En pause…).
      def status=(text)
        @status_text = text
        refresh_subtitle
      end

      private

      # Assemble le curseur puis la rangée couverture / boutons / volume.
      def build
        @current_artist = nil
        @status_text = "Prêt"
        @root = Gtk::Box.new(:vertical, 10)
        @root.add_css_class("player-bar")
        @root.append(progress_row)
        @root.append(controls_row)
        refresh_subtitle
      end

      # Temps écoulé, curseur orange, durée totale.
      def progress_row
        row = Gtk::Box.new(:horizontal, 10)

        @elapsed = time_label("0:00", align: 1)
        row.append(@elapsed)

        @scale = Gtk::Scale.new(:horizontal, 0, 1, 1)
        @scale.hexpand = true
        @scale.draw_value = false
        @scale.sensitive = false
        @scale.signal_connect("change-value") do |_scale, _scroll, value|
          @seeking = true
          @on_seek&.call(value)
          @seeking = false
          true
        end
        row.append(@scale)

        @total = time_label("0:00", align: 0)
        row.append(@total)
        row
      end

      # Couverture et titre à gauche, boutons au centre, volume à droite.
      def controls_row
        row = Gtk::CenterBox.new
        row.start_widget = now_playing
        row.center_widget = transport
        row.end_widget = volume_box
        row
      end

      # Pastille orange, titre du morceau, artiste et état.
      def now_playing
        box = Gtk::Box.new(:horizontal, 12)
        box.hexpand = true
        box.append(cover)

        text = Gtk::Box.new(:vertical, 2)
        text.valign = :center
        text.hexpand = true
        @title = Gtk::Label.new("Aucun morceau")
        @title.xalign = 0
        @title.ellipsize = :end
        @title.add_css_class("now-title")
        @subtitle = Gtk::Label.new("Prêt")
        @subtitle.xalign = 0
        @subtitle.ellipsize = :end
        @subtitle.add_css_class("dim-label")
        text.append(@title)
        text.append(@subtitle)
        box.append(text)
        box
      end

      # Carré orange avec la première lettre du morceau.
      def cover
        frame = Gtk::Overlay.new
        frame.add_css_class("cover")
        frame.valign = :center
        frame.set_size_request(48, 48)

        @mark = Gtk::Label.new("♪")
        @mark.halign = :center
        @mark.valign = :center
        @mark.hexpand = true
        @mark.vexpand = true
        frame.child = @mark

        @art = Gtk::Picture.new
        @art.hexpand = true
        @art.vexpand = true
        @art.content_fit = :cover
        @art.can_shrink = true
        @art.visible = false
        frame.add_overlay(@art)
        frame
      end

      # Cherche la pochette sans bloquer l'interface.
      def load_art(track)
        path = track.path
        Thread.new do
          art = Artwork.for(path)
          GLib::Idle.add do
            show_art(art) if @shown_path == path
            false
          end
        rescue StandardError
          nil
        end
      end

      # Aléatoire, répétition, puis précédent, lecture, stop et suivant.
      def transport
        controls = Gtk::Box.new(:horizontal, 8)
        controls.halign = :center
        @shuffle = Icons.button(:shuffle, "Lecture aléatoire", "transport", size: 18)
        @repeat = Icons.button(:repeat, "Répéter", "transport", size: 18)
        @previous = Icons.button(:previous, "Morceau précédent", "transport", size: 22)
        @play = Icons.button(:play, "Lire", "play-toggle", size: 24)
        @stop = Icons.button(:stop, "Arrêter", "transport", size: 18)
        @next = Icons.button(:next, "Morceau suivant", "transport", size: 22)
        @shuffle.signal_connect("clicked") { @on_shuffle&.call }
        @repeat.signal_connect("clicked") { @on_repeat&.call }
        @previous.signal_connect("clicked") { @on_previous&.call }
        @play.signal_connect("clicked") { @on_play_pause&.call }
        @stop.signal_connect("clicked") { @on_stop&.call }
        @next.signal_connect("clicked") { @on_next&.call }
        controls.append(@shuffle)
        controls.append(@repeat)
        controls.append(@previous)
        controls.append(@play)
        controls.append(@stop)
        controls.append(@next)
        controls
      end

      # Ajoute ou retire la classe qui colore un bouton selon le thème.
      def toggle_button(button, active)
        if active
          button.add_css_class("toggled")
        else
          button.remove_css_class("toggled")
        end
      end

      # Première lettre du titre, ou une note s'il n'y a pas de morceau.
      def monogram(track)
        letter = track&.title.to_s.strip[0]
        return "♪" if letter.nil? || letter.empty?

        letter.upcase
      end

      # « Artiste  ·  Lecture en cours », en ignorant un artiste inconnu.
      def refresh_subtitle
        artist = @current_artist
        artist = nil if artist.nil? || artist.empty? || artist == "—"
        @subtitle.label = [artist, @status_text].compact.reject(&:empty?).join("  ·  ")
      end

      # Haut-parleur, curseur de 0 à 100, et pourcentage.
      def volume_box
        box = Gtk::Box.new(:horizontal, 4)
        box.halign = :end

        @mute = Icons.button(:volume_high, "Couper le son", "transport", size: 20)
        @mute.signal_connect("clicked") { @on_mute&.call }
        box.append(@mute)

        @volume_scale = Gtk::Scale.new(:horizontal, 0, 100, 1)
        @volume_scale.draw_value = false
        @volume_scale.hexpand = false
        @volume_scale.width_request = 110
        @volume_scale.value = 100
        @volume_scale.tooltip_text = "Volume 100 %"
        @volume_scale.signal_connect("change-value") do |_scale, _scroll, value|
          @on_volume&.call(value)
          false
        end
        box.append(@volume_scale)

        @volume_label = Gtk::Label.new("100")
        @volume_label.width_request = 32
        @volume_label.xalign = 1
        @volume_label.add_css_class("time")
        box.append(@volume_label)
        box
      end

      # Étiquette de temps à largeur fixe, pour que le curseur ne saute pas.
      def time_label(text, align:)
        label = Gtk::Label.new(text)
        label.width_request = 52
        label.xalign = align
        label.add_css_class("time")
        label
      end
    end
  end
end
