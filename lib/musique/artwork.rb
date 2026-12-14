require "digest"
require "fileutils"

module Musique
  # Pochette ou première image, mise en cache pour ne pas relancer ffmpeg à chaque affichage.
  module Artwork
    DIR = File.join(Dir.home, ".cache", "musique", "covers")

    # Chemin PNG, ou nil s'il n'y a pas d'image.
    def self.for(path)
      FileUtils.mkdir_p(DIR)
      key = Digest::SHA1.hexdigest(path.to_s)
      png = File.join(DIR, "#{key}.png")
      return png if File.file?(png) && File.size(png).positive?

      marker = File.join(DIR, "#{key}.none")
      return nil if File.file?(marker)

      extracted = system(
        "ffmpeg", "-y", "-v", "error", "-i", path,
        "-map", "0:v:0", "-frames:v", "1", png,
        out: File::NULL, err: File::NULL
      )
      if extracted && File.file?(png) && File.size(png).positive?
        png
      else
        FileUtils.rm_f(png)
        File.write(marker, "")
        nil
      end
    end
  end
end
