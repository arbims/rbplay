# Lance le lecteur. La logique est dans lib/musique.
require_relative "lib/musique"

Musique.run if $PROGRAM_NAME == __FILE__
