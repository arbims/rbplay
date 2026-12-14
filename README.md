# rbplay

<img src="assets/rbplay.svg" alt="Icône rbplay" width="96">

Lecteur desktop Ruby avec GTK 4. Ajoutez des morceaux, cherchez dans la liste,
puis pilotez la lecture avec les boutons précédent, lecture / pause, stop et suivant.
Le volume se règle avec le curseur à droite de la barre. Le haut-parleur coupe le son.
La bibliothèque est conservée d'un lancement à l'autre.

Lecture aléatoire, répétition (liste ou morceau), ajout d'un dossier, retrait d'un morceau,
glisser-déposer et lecture vidéo sont disponibles. La pochette s'affiche quand le fichier
en a une. Au prochain lancement, le curseur reprend là où il s'était arrêté.

Raccourcis : Espace lecture, flèches pour avancer ou reculer, Ctrl+flèches pour changer
de morceau, Suppr pour retirer, Ctrl+O pour ouvrir, Ctrl+F pour chercher, M pour couper
le son, F11 pour agrandir la vidéo, Échap pour revenir.

Les couleurs, les icônes et le mode clair ou sombre suivent le thème du bureau.
Sur Ubuntu, c'est Yaru, y compris la couleur d'accent choisie dans les paramètres.

## Installer

Depuis un clone GitHub, sur Ubuntu ou Debian :

```sh
git clone <adresse-du-dépôt>
cd rbplay
./install.sh
```

S'il manque des paquets, le script demande le mot de passe administrateur et installe Ruby, les outils de compilation, GTK 4, PulseAudio et FFmpeg (`ffmpeg` et `ffprobe`). Il installe ensuite les gems dans le dossier personnel, et compile le petit programme qui coupe le son dès la pause.

rbplay apparaît dans la grille GNOME, avec son icône. On peut aussi le lancer avec la commande `rbplay`.

## Lancer sans installer

Ruby, GTK 4, PulseAudio et FFmpeg doivent déjà être installés. Ensuite :

```sh
bundle install
bundle exec ruby main.rb
```

## Structure

```
main.rb                      lance l'application
lib/musique.rb               charge les modules
lib/musique/track.rb         un morceau (titre, artiste, album, durée)
lib/musique/metadata.rb      tags et durée via ffprobe
lib/musique/library.rb       ajouts, recherche, morceau suivant
lib/musique/playback.rb      lecture audio : play, pause, seek, stop
lib/musique/video_playback.rb lecture vidéo
lib/musique/pulse_gate.rb    coupure immédiate du son
lib/musique/artwork.rb       pochettes
ext/pulse-gate.c             programme PulseAudio
install.sh                   lanceur GNOME et icône
lib/musique/icons.rb         boutons à icônes
lib/musique/application.rb   application GTK
lib/musique/ui/window.rb     fenêtre, relie liste et lecture
lib/musique/ui/track_list.rb recherche et liste
lib/musique/ui/player_bar.rb barre de contrôle
lib/musique/ui/styles.rb     feuille de style
assets/icons/                icônes SVG
assets/player.css            barre sombre et accent orange
```
