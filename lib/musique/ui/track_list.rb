module Musique
  module UI
    # Bibliothèque : en-têtes, lignes cliquables, compteur et état vide.
    class TrackList
      def initialize
        @refreshing = false
        @on_activate = nil
        @on_select = nil
        @search = Gtk::SearchEntry.new
        @search.placeholder_text = "Rechercher un morceau, un artiste, un album…"
        @search.width_request = 320
        @search.hexpand = true
        build
      end

      # Carte à placer dans la fenêtre.
      def widget
        @root
      end

      # Champ de recherche, rangé dans l'en-tête de la fenêtre.
      def search_widget
        @search
      end

      # Texte actuellement saisi dans la recherche.
      def query
        @search.text
      end

      # Appelé à chaque frappe dans le champ de recherche.
      def on_search(&block)
        @search.signal_connect("search-changed") { block.call(@search.text) }
      end

      # Vide la recherche. Le signal search-changed rafraîchit ensuite la liste.
      def clear_search
        @search.text = ""
      end

      # Double-clic (ou Entrée) sur une ligne : lancer ce morceau.
      def on_activate(&block)
        @on_activate = block
      end

      # Changement de la ligne surlignée.
      def on_select(&block)
        @on_select = block
      end

      # Textes du panneau affiché quand la liste n'a aucune ligne.
      def show_empty(title:, body:)
        @empty_title.label = title
        @empty_body.label = body
      end

      # Reconstruit les lignes visibles.
      # +playing+ reçoit la classe CSS qui marque le morceau en cours.
      def show_tracks(tracks, selected:, playing:, total:)
        @refreshing = true
        @count.label = count_text(tracks.length, total)
        @list.children.to_a.each { |row| @list.remove(row) }

        tracks.each_with_index do |track, index|
          row = build_row(track, index: index + 1, playing: track == playing)
          @list.append(row)
          @list.select_row(row) if track == selected
        end

        empty = tracks.empty?
        @empty.visible = empty
        @columns.visible = !empty
        @scroll.visible = !empty
      ensure
        @refreshing = false
      end

      # Change seulement le morceau marqué en lecture, sans reconstruire les lignes.
      def show_playing(track)
        @refreshing = true
        @list.children.each_with_index do |row, index|
          playing = track_of(row) == track
          if playing
            row.add_css_class("playing")
          else
            row.remove_css_class("playing")
          end
          label = row.instance_variable_get(:@index_label)
          label.label = playing ? "►" : (index + 1).to_s if label
        end
      ensure
        @refreshing = false
      end

      private

      # Carte : titre, colonnes, liste, ou message vide.
      def build
        @root = Gtk::Box.new(:vertical, 0)
        @root.add_css_class("library-card")
        @root.hexpand = true
        @root.vexpand = true

        @root.append(title_row)
        @columns = header
        @root.append(@columns)

        @list = Gtk::ListBox.new
        @list.selection_mode = :single
        @list.signal_connect("row-activated") do |_list, row|
          @on_activate&.call(track_of(row))
        end
        @list.signal_connect("row-selected") do |_list, row|
          next if @refreshing

          @on_select&.call(row && track_of(row))
        end

        @scroll = Gtk::ScrolledWindow.new
        @scroll.has_frame = false
        @scroll.hexpand = true
        @scroll.vexpand = true
        @scroll.child = @list
        @root.append(@scroll)
        @root.append(empty_state)
        @columns.visible = false
        @scroll.visible = false
      end

      # « Bibliothèque » et le nombre de morceaux affichés.
      def title_row
        row = Gtk::Box.new(:horizontal, 12)
        row.margin_top = 18
        row.margin_bottom = 10
        row.margin_start = 18
        row.margin_end = 18

        heading = Gtk::Label.new("Bibliothèque")
        heading.xalign = 0
        heading.hexpand = true
        heading.add_css_class("library-title")
        row.append(heading)

        @count = Gtk::Label.new("Aucun morceau")
        @count.xalign = 1
        @count.add_css_class("dim-label")
        row.append(@count)
        row
      end

      # Ligne d'en-tête # / Titre / Artiste / Album / Durée.
      def header
        grid = column_grid
        grid.add_css_class("column-header")
        grid.margin_bottom = 4
        ["#", "Titre", "Artiste", "Album", "Durée"].each_with_index do |text, column|
          label = Gtk::Label.new(text)
          label.add_css_class("column-title")
          label.add_css_class("dim-label")
          if column.zero?
            label.xalign = 0.5
            label.width_request = 36
          elsif column == 4
            label.xalign = 1
            label.width_request = 56
          else
            label.xalign = 0
            label.hexpand = true
          end
          grid.attach(label, column, 0, 1, 1)
        end
        grid
      end

      # Une ligne de la liste, liée à son objet Track.
      def build_row(track, index:, playing:)
        row = Gtk::ListBoxRow.new
        row.instance_variable_set(:@track, track)
        row.add_css_class("playing") if playing

        grid = column_grid
        number = Gtk::Label.new(playing ? "►" : index.to_s)
        row.instance_variable_set(:@index_label, number)
        number.add_css_class("index")
        number.xalign = 0.5
        number.width_request = 36
        grid.attach(number, 0, 0, 1, 1)

        cells = [
          [track.title, "track-title", 0],
          [track.artist, "dim-label", 0],
          [album_text(track), "dim-label", 0],
          [track.duration, "time", 1]
        ]
        cells.each_with_index do |(text, css, align), offset|
          label = Gtk::Label.new(text)
          label.xalign = align
          label.ellipsize = :end
          label.add_css_class(css)
          label.hexpand = offset < 3
          label.width_request = 56 if offset == 3
          grid.attach(label, offset + 1, 0, 1, 1)
        end

        row.child = grid
        row.tooltip_text = "Vidéo" if track.video
        row
      end

      # L'album, ou « Vidéo » quand le fichier n'a pas d'album et contient une image.
      def album_text(track)
        album = track.album
        return "Vidéo" if track.video && (album.nil? || album.empty? || album == "—")

        album
      end

      # Grille partagée par l'en-tête et les lignes, pour que les colonnes s'alignent.
      def column_grid
        grid = Gtk::Grid.new
        grid.column_spacing = 16
        grid.hexpand = true
        grid.margin_start = 12
        grid.margin_end = 16
        grid.margin_top = 8
        grid.margin_bottom = 8
        grid
      end

      # « 12 morceaux », « 2 sur 12 », ou « Aucun morceau ».
      def count_text(shown, total)
        return "Aucun morceau" if total.zero?
        return (total == 1 ? "1 morceau" : "#{total} morceaux") if shown == total

        "#{shown} sur #{total}"
      end

      # Logo et texte centrés quand il n'y a rien à lister.
      def empty_state
        @empty = Gtk::Box.new(:vertical, 8)
        @empty.vexpand = true
        @empty.valign = :center
        @empty.halign = :center
        @empty.margin_bottom = 24

        logo = Icons.image(:logo, 72)
        logo.halign = :center
        @empty.append(logo)

        @empty_title = Gtk::Label.new("Bibliothèque vide")
        @empty_title.add_css_class("empty-title")
        @empty_title.halign = :center
        @empty.append(@empty_title)

        @empty_body = Gtk::Label.new("Ajoutez des fichiers audio ou vidéo pour commencer.")
        @empty_body.add_css_class("dim-label")
        @empty_body.justify = :center
        @empty_body.wrap = true
        @empty_body.width_request = 360
        @empty_body.halign = :center
        @empty.append(@empty_body)
        @empty
      end

      # Retrouve le Track stocké sur la ligne GTK.
      def track_of(row)
        row.instance_variable_get(:@track)
      end
    end
  end
end
