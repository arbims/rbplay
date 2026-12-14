module Musique
  # Bibliothèque en mémoire : ajouts, recherche et passage au morceau voisin.
  class Library
    Result = Struct.new(:added, :missing_metadata, keyword_init: true)

    attr_reader :tracks

    def initialize
      @tracks = []
    end

    # Ajoute les chemins qui ne sont pas déjà présents.
    # Les doublons sont ignorés. Les fichiers sans tags restent lisibles.
    def add(paths)
      fresh = paths.uniq.reject { |path| @tracks.any? { |track| track.path == path } }
      missing = 0
      reads = Metadata.read_many(fresh)
      fresh.each do |path|
        metadata = reads[path]
        missing += 1 unless metadata
        @tracks << Track.from_file(path, metadata)
      end
      Result.new(added: fresh.length, missing_metadata: missing)
    end

    # Filtre les morceaux dont le titre, l'artiste ou l'album contient +query+.
    def search(query)
      needle = query.to_s.downcase
      @tracks.select { |track| track.matches?(needle) }
    end

    # Retire un morceau de la liste.
    def remove(track)
      @tracks.delete(track)
    end

    # Morceau à +step+ positions.
    # Sans boucle, retourne nil au-delà des extrémités.
    def neighbor(track, step, wrap:)
      return nil if @tracks.empty?
      return @tracks.first unless track && (index = @tracks.index(track))

      target = index + step
      return @tracks[target % @tracks.length] if wrap
      return nil if target.negative? || target >= @tracks.length

      @tracks[target]
    end

    # Un autre morceau au hasard. Nil s'il n'y en a qu'un.
    def random_other(track)
      pool = @tracks.reject { |item| item == track }
      pool.sample
    end
  end
end
