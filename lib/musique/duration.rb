module Musique
  module Duration
    # Convertit des secondes en texte "minutes:secondes" (ex. 185 -> "3:05").
    # Retourne "—" quand la durée est inconnue.
    def self.format(seconds)
      return "—" unless seconds

      minutes, rest = [seconds.to_i, 0].max.divmod(60)
      "%d:%02d" % [minutes, rest]
    end
  end
end
