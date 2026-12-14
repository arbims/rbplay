module Musique
  module UI
    # Fenêtre principale. Relie la bibliothèque, la lecture et les deux panneaux.
    class Window
      def initialize(application)
        @library = Library.new
        @playback = Player.new
        @selected = nil
        @timer = nil
        @volume_apply = nil
        @file_chooser = nil
        @shuffle = false
        @repeat = :all
        @history = []
        @expanded = false

        @window = Gtk::ApplicationWindow.new(application)
        @window.title = "rbplay"
        @window.add_css_class("musique")
        @window.default_width = 1100
        @window.default_height = 800
        @window.signal_connect("close-request") { close_player }

        build
        wire
        @player.show_shuffle(@shuffle)
        @player.show_repeat(@repeat)
        restore_library
        render_tracks
        restore_resume
      end

      # Affiche la fenêtre.
      def present
        @window.present
      end

      private

      # En-tête, carte de la bibliothèque, puis barre de lecture.
      def build
        @tracks = TrackList.new
        @window.titlebar = header

        root = Gtk::Box.new(:vertical, 0)
        @window.child = root

        @content = Gtk::Box.new(:vertical, 0)
        @content.hexpand = true
        @content.vexpand = true
        @content.margin_start = 16
        @content.margin_end = 16
        @content.margin_top = 4
        @content.margin_bottom = 12
        @content.append(@playback.video_widget)
        @content.append(@tracks.widget)
        root.append(@content)

        @player = PlayerBar.new
        root.append(@player.widget)
      end

      # Marque à gauche, recherche au centre, ajout à droite.
      def header
        bar = Gtk::HeaderBar.new
        bar.show_title_buttons = true
        # WSLg n'annonce que Fermer. On force Réduire, Agrandir et Fermer.
        bar.decoration_layout = ":minimize,maximize,close"
        bar.pack_start(brand)
        bar.title_widget = @tracks.search_widget
        bar.pack_end(remove_button)
        bar.pack_end(folder_button)
        bar.pack_end(add_button)
        bar
      end

      # Logo et nom du lecteur.
      def brand
        box = Gtk::Box.new(:horizontal, 8)
        box.append(Icons.image(:logo, 28))
        title = Gtk::Label.new("rbplay")
        title.add_css_class("brand")
        box.append(title)
        box
      end

      # Bouton d'ajout, dans l'en-tête.
      def add_button
        @add_button = Gtk::Button.new
        @add_button.add_css_class("flat")
        @add_button.add_css_class("add-tracks")
        @add_button.tooltip_text = "Ajouter des fichiers"
        row = Gtk::Box.new(:horizontal, 8)
        row.append(Icons.image(:add, 16))
        row.append(Gtk::Label.new("Ajouter"))
        @add_button.child = row
        @add_button
      end

      # Ouvre un dossier et ajoute les fichiers audio qu'il contient.
      def folder_button
        @folder_button = icon_button(:folder, "Ajouter un dossier")
      end

      # Retire de la bibliothèque le morceau sélectionné.
      def remove_button
        @remove_button = icon_button(:remove, "Retirer le morceau")
      end

      # Bouton d'en-tête avec une icône du thème, sans le gabarit des commandes de lecture.
      def icon_button(name, tooltip)
        button = Gtk::Button.new
        button.child = Icons.image(name, 16)
        button.tooltip_text = tooltip
        button.add_css_class("flat")
        button
      end

      # Branche les actions de l'interface sur la bibliothèque et la lecture.
      def wire
        @add_button.signal_connect("clicked") { open_files }
        @folder_button.signal_connect("clicked") { open_folder }
        @remove_button.signal_connect("clicked") { remove_selected }
        @player.on_shuffle { toggle_shuffle }
        @player.on_repeat { cycle_repeat }
        install_shortcuts
        install_drop
        @tracks.on_search { render_tracks }
        @tracks.on_activate { |track| play_track(track) }
        @tracks.on_select { |track| @selected = track }
        @player.on_previous { move_track(-1) }
        @player.on_next { move_track(1) }
        @player.on_play_pause { play_or_pause }
        @player.on_stop { stop }
        @player.on_seek { |seconds| seek_to(seconds) }
        @player.on_volume { |level| set_volume(level) }
        @player.on_mute { toggle_mute }
        @playback.on_expand { @expanded ? collapse_video : expand_video }
        @window.signal_connect("notify::fullscreened") do
          collapse_video if @expanded && !@window.fullscreened?
        end
      end

      # Ouvre le sélecteur et ajoute les fichiers choisis. Un seul dialogue à la fois.
      def open_files
        return if @file_chooser

        filters, selected = media_filters

        dialog = Gtk::FileDialog.new
        dialog.title = "Ajouter des fichiers"
        dialog.accept_label = "_Ajouter"
        dialog.filters = filters
        dialog.default_filter = selected

        @file_chooser = dialog
        dialog.open_multiple(@window) do |_source, result|
          begin
            files = dialog.open_multiple_finish(result)
            paths = files.n_items.times.filter_map { |index| files.get_item(index).path }
            add_tracks(paths)
          rescue Gtk::DialogError::Dismissed, Gtk::DialogError::Cancelled
            nil
          rescue GLib::Error => e
            @player.status = "Impossible d'ouvrir les fichiers : #{e.message}"
          ensure
            @file_chooser = nil
          end
        end
      end

      # Ajoute tous les fichiers audio d'un dossier, y compris les sous-dossiers.
      def open_folder
        return if @file_chooser

        dialog = Gtk::FileDialog.new
        dialog.title = "Ajouter un dossier"
        dialog.accept_label = "_Ajouter"
        @file_chooser = dialog
        dialog.select_folder(@window) do |_source, result|
          begin
            folder = dialog.select_folder_finish(result)
            add_tracks(media_under(folder.path))
          rescue Gtk::DialogError::Dismissed, Gtk::DialogError::Cancelled
            nil
          rescue GLib::Error => e
            @player.status = "Impossible d'ouvrir le dossier : #{e.message}"
          ensure
            @file_chooser = nil
          end
        end
      end

      # Filtres du sélecteur : tout, audio seul, vidéo seule.
      def media_filters
        all = file_filter("Audio et vidéo", Metadata::AUDIO_GLOBS + Metadata::VIDEO_GLOBS)
        audio = file_filter("Fichiers audio", Metadata::AUDIO_GLOBS)
        video = file_filter("Fichiers vidéo", Metadata::VIDEO_GLOBS)
        filters = Gio::ListStore.new(Gtk::FileFilter)
        filters.append(all)
        filters.append(audio)
        filters.append(video)
        [filters, all]
      end

      def file_filter(name, patterns)
        filter = Gtk::FileFilter.new
        filter.name = name
        patterns.each { |pattern| filter.add_pattern(pattern) }
        filter
      end

      # Chemins audio ou vidéo trouvés sous +directory+.
      def media_under(directory)
        return [] unless directory && Dir.exist?(directory)

        Dir.glob(File.join(directory, "**", "*"))
          .select { |path| File.file?(path) && Metadata.media?(path) }
          .sort
      end

      # Enregistre les nouveaux chemins, les sauve, et résume le résultat.
      def add_tracks(paths)
        if paths.nil? || paths.empty?
          @player.status = "Aucun fichier audio ou vidéo"
          return
        end

        result = @library.add(paths)
        save_library
        render_tracks
        @player.status = status_for(result)
      end

      # Recharge la bibliothèque du lancement précédent.
      def restore_library
        paths = Storage.read_paths
        @library.add(paths) unless paths.empty?
      end

      # Replace le dernier fichier sur le curseur, sans le lancer.
      def restore_resume
        data = Storage.read_resume
        return unless data

        track = @library.tracks.find { |item| item.path == data["path"] }
        return unless track

        offset = data["position"].to_f
        @selected = track
        @playback.cue(track, offset)
        @player.show_track(track)
        @player.show_duration(track.seconds)
        @player.show_position(offset)
        @player.status = offset.positive? ? "Reprise à #{Duration.format(offset)}" : "Prêt"
        refresh_controls
        render_tracks
      end

      # Mémorise le fichier en cours et la position.
      def save_resume
        track = @playback.track
        return unless track

        Storage.write_resume(
          "path" => track.path,
          "position" => @playback.position.to_f.round(2)
        )
      end

      # Écrit les chemins dans le dossier de configuration.
      def save_library
        Storage.write_paths(@library.tracks.map(&:path))
      end

      # Retire le morceau sélectionné, ou celui qui est en lecture.
      def remove_selected
        track = @selected || @playback.track
        unless track
          @player.status = "Sélectionnez un morceau à retirer"
          return
        end

        playing = track == @playback.track
        @library.remove(track)
        @history.delete(track)
        @selected = nil if @selected == track
        stop if playing
        @player.show_track(nil) if playing
        save_library
        render_tracks
        @player.status = "Morceau retiré"
      end

      # Phrase de statut après un ajout (rien de neuf, ou métadonnées manquantes).
      def status_for(result)
        return "Ces fichiers sont déjà dans la bibliothèque" if result.added.zero?

        added = result.added == 1 ? "1 fichier ajouté" : "#{result.added} fichiers ajoutés"
        return added unless result.missing_metadata.positive?

        "#{added} ; métadonnées indisponibles pour #{result.missing_metadata}"
      end

      # Réaffiche la liste filtrée et le message vide adapté.
      def render_tracks
        visible = @library.search(@tracks.query)
        @selected = nil unless visible.include?(@selected)
        if @library.tracks.empty?
          @tracks.show_empty(title: "Bibliothèque vide", body: "Ajoutez des fichiers audio ou vidéo pour commencer.")
        else
          @tracks.show_empty(title: "Aucun résultat", body: "Essayez un autre titre, artiste ou album.")
        end
        @tracks.show_tracks(visible, selected: @selected, playing: @playback.track, total: @library.tracks.length)
      end

      # Le bouton central : pause si ça joue, reprise si c'est en pause, sinon lecture.
      def play_or_pause
        if @playback.active?
          @playback.toggle_pause
          @player.status = @playback.paused? ? "En pause" : "Lecture en cours"
          refresh_controls
        else
          play_selected
        end
      end

      # Lit la sélection, sinon le morceau déjà affiché, sinon le premier de la liste.
      # Reprend à la position du curseur si l'utilisateur a cherché dans ce morceau.
      def play_selected
        track = @selected || @playback.track || @library.tracks.first
        unless track
          @player.status = "Ajoutez d'abord un morceau"
          return
        end

        offset = track == @playback.track ? @playback.position : 0.0
        play_track(track, offset)
      end

      # Démarre +track+ à +offset+ secondes et arme le rafraîchissement de la barre.
      def play_track(track, offset = 0.0)
        return unless track

        collapse_video unless track.video
        cancel_timer
        unless @playback.play(track, offset)
          @player.status = "ffmpeg est requis (installez FFmpeg)"
          refresh_controls
          return
        end

        @player.show_track(track)
        @player.show_duration(track.seconds)
        @player.status = "Lecture en cours"
        refresh_controls
        refresh_progress
        @tracks.show_playing(track)
        start_timer
      end

      # Passe au morceau précédent ou suivant, selon l'aléatoire et la répétition.
      def move_track(step)
        advance(step)
      end

      # Bascule la lecture aléatoire.
      def toggle_shuffle
        @shuffle = !@shuffle
        @history.clear unless @shuffle
        @player.show_shuffle(@shuffle)
        @player.status = @shuffle ? "Lecture aléatoire" : "Lecture dans l'ordre"
      end

      # Enchaîne : désactivée, toute la liste, puis le morceau en cours.
      def cycle_repeat
        @repeat = { off: :all, all: :one, one: :off }.fetch(@repeat)
        @player.show_repeat(@repeat)
        @player.status = {
          off: "Répétition désactivée",
          all: "Répéter la liste",
          one: "Répéter ce morceau"
        }.fetch(@repeat)
      end

      # Règle le volume de 0 à 100 et l'envoie au morceau en cours.
      def set_volume(level)
        @playback.volume = level
        @player.show_volume(@playback.volume, muted: @playback.muted?)
        schedule_volume
      end

      # Coupe le son ou le rétablit au niveau du curseur.
      def toggle_mute
        @playback.toggle_mute
        @player.show_volume(@playback.volume, muted: @playback.muted?)
      end

      # Regroupe les mouvements du curseur pour ne pas inonder ffmpeg.
      def schedule_volume
        return if @volume_apply

        @volume_apply = GLib::Timeout.add(40) do
          @volume_apply = nil
          @playback.apply_volume
          false
        end
      end

      # Déplace la lecture à la position choisie sur le curseur.
      def seek_to(seconds)
        position = @playback.seek(seconds)
        return if position.nil?

        refresh_progress
      end

      # Plein écran : la liste et l'en-tête s'effacent, l'image prend la place.
      def expand_video
        return if @expanded
        return unless @playback.track&.video

        @expanded = true
        @tracks.widget.visible = false
        @window.titlebar.visible = false
        @content.margin_start = 0
        @content.margin_end = 0
        @content.margin_top = 0
        @content.margin_bottom = 0
        @window.fullscreen
        @playback.show_expanded(true)
        GLib::Timeout.add(250) do
          @playback.sharpen
          false
        end
      end

      # Revenir à la fenêtre normale, avec la bibliothèque.
      def collapse_video
        return unless @expanded

        @expanded = false
        @tracks.widget.visible = true
        @window.titlebar.visible = true
        @content.margin_start = 16
        @content.margin_end = 16
        @content.margin_top = 4
        @content.margin_bottom = 12
        @window.unfullscreen
        @playback.show_expanded(false)
      end

      # Coupe le son et remet le curseur au début.
      def stop
        collapse_video
        cancel_timer
        @playback.stop
        @player.status = "Arrêté"
        refresh_controls
        refresh_progress
      end

      # Aligne icône, curseur et temps sur l'état réel de la lecture.
      def refresh_controls
        state = if @playback.active? && !@playback.paused?
          :playing
        elsif @playback.paused?
          :paused
        else
          :stopped
        end
        @player.show_playback(state)
        @player.show_duration(@playback.track&.seconds)
      end

      # Affiche la position courante, sans dépasser la fin du morceau.
      def refresh_progress
        position = @playback.position
        total = @playback.track&.seconds.to_f
        position = total if total.positive? && position > total
        @player.show_position(position)
      end

      # Horloge d'interface : avance le curseur et enchaîne à la fin du morceau.
      def start_timer
        return if @timer

        @timer = GLib::Timeout.add(250) { tick }
      end

      # Un tick : fin de morceau, ou simple mise à jour du temps.
      def tick
        if @playback.poll == :finished
          @timer = nil
          if @playback.failed?
            @player.status = @playback.error_message
            refresh_controls
            save_resume
            return false
          end
          track_finished
          return false
        end

        @resume_ticks = @resume_ticks.to_i + 1
        save_resume if (@resume_ticks % 8).zero?
        refresh_progress
        true
      end

      # À la fin d'un morceau : le rejoue, enchaîne, ou s'arrête.
      def track_finished
        if @repeat == :one && @playback.track
          play_track(@playback.track)
        else
          advance(1)
        end
      end

      # Choisit le morceau à +step+ et le lance. S'arrête s'il n'y a pas de suite.
      def advance(step)
        return if @library.tracks.empty?

        current = @playback.track || @selected
        nxt = choose_track(current, step)
        unless nxt
          stop
          @player.status = "Lecture terminée"
          return
        end

        @history << current if current && step.positive? && @shuffle
        play_track(nxt)
      end

      # Morceau suivant ou précédent, en tenant compte du mélange et de la répétition.
      def choose_track(current, step)
        if @shuffle && step.negative?
          return @history.pop || @library.random_other(current) || (@repeat == :all ? current : nil)
        end

        if @shuffle && step.positive?
          return @library.random_other(current) || (@repeat == :all ? current : nil)
        end

        @library.neighbor(current, step, wrap: @repeat == :all)
      end

      # Déplace la lecture de quelques secondes avec les flèches.
      def seek_by(seconds)
        return unless @playback.track

        seek_to(@playback.position + seconds)
      end

      # Raccourcis : espace lecture, flèches, suppression, ouverture, recherche, sourdine.
      def install_shortcuts
        keys = Gtk::EventControllerKey.new
        keys.propagation_phase = :capture
        keys.signal_connect("key-pressed") { |_controller, keyval, _code, state| on_key(keyval, state) }
        @window.add_controller(keys)
      end

      # Traite un raccourci. Retourne true si la touche a été utilisée.
      def on_key(keyval, state)
        name = Gdk::Keyval.to_name(keyval).to_s
        if name == "Escape" && @expanded
          collapse_video
          return true
        end
        if name == "F11" && @playback.track&.video && (@playback.active? || @expanded)
          @expanded ? collapse_video : expand_video
          return true
        end
        if control?(state) && name == "o"
          open_files
          return true
        end
        if control?(state) && name == "f"
          @tracks.search_widget.grab_focus
          return true
        end
        return false if search_focused?

        case name
        when "space" then play_or_pause
        when "Left"
          control?(state) ? move_track(-1) : seek_by(-5)
        when "Right"
          control?(state) ? move_track(1) : seek_by(5)
        when "Delete", "KP_Delete" then remove_selected
        when "m", "M" then toggle_mute
        else
          return false
        end
        true
      end

      # Vrai si la touche Contrôle est enfoncée.
      def control?(state)
        (state.to_i & Gdk::ModifierType::CONTROL_MASK.to_i).nonzero?
      end

      # Vrai quand le curseur est dans la recherche, pour laisser taper le texte.
      def search_focused?
        widget = @window.focus_widget
        while widget
          return true if widget == @tracks.search_widget
          widget = widget.respond_to?(:parent) ? widget.parent : nil
        end
        false
      end

      # Dépose des fichiers ou un dossier sur la fenêtre pour les ajouter.
      def install_drop
        drop = Gtk::DropTarget.new(Gdk::FileList.gtype, :copy)
        drop.signal_connect("drop") do |_target, files, _x, _y|
          paths = Array(files.files).filter_map do |file|
            path = file.path
            next unless path

            File.directory?(path) ? media_under(path) : path
          end
          add_tracks(paths.flatten.select { |path| Metadata.media?(path) })
          true
        end
        @window.add_controller(drop)
      end

      # Retire l'horloge d'interface.
      def cancel_timer
        GLib::Source.remove(@timer) if @timer
        @timer = nil
      end

      # Arrête le son avant de laisser la fenêtre se fermer.
      def close_player
        save_resume
        cancel_timer
        @playback.stop
        save_library
        PulseGate.stop
        false
      end
    end
  end
end
