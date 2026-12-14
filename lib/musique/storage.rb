require "fileutils"

module Musique
  # Mémorise les chemins de la bibliothèque entre deux lancements.
  class Storage
    PATH = File.join(Dir.home, ".config", "musique", "library.json")
    RESUME = File.join(Dir.home, ".config", "musique", "resume.json")

    # Chemins encore présents sur le disque.
    def self.read_paths
      return [] unless File.file?(PATH)

      data = JSON.parse(File.read(PATH))
      return [] unless data.is_a?(Array)

      data.select { |path| path.is_a?(String) && File.file?(path) }
    rescue JSON::ParserError, SystemCallError
      []
    end

    # Écrit la liste des chemins. Crée le dossier de configuration si besoin.
    def self.write_paths(paths)
      FileUtils.mkdir_p(File.dirname(PATH))
      File.write(PATH, JSON.generate(paths))
    end

    # Dernier fichier et position, si le fichier est encore là.
    def self.read_resume
      return nil unless File.file?(RESUME)

      data = JSON.parse(File.read(RESUME))
      return nil unless data.is_a?(Hash) && data["path"].is_a?(String) && File.file?(data["path"])

      data
    rescue JSON::ParserError, SystemCallError
      nil
    end

    def self.write_resume(data)
      FileUtils.mkdir_p(File.dirname(RESUME))
      File.write(RESUME, JSON.generate(data))
    end
  end
end
