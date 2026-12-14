#!/bin/sh
# Installe rbplay dans la session : paquets système, gems, lanceur GNOME, icône.
set -eu

ROOT="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
APP_ID="local.rbplay.Player"
PREFIX="${HOME}/.local"
CACHE="${HOME}/.cache/musique"
BUNDLE_DIR="${HOME}/.local/share/rbplay/bundle"

as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  else
    sudo "$@"
  fi
}

pkg_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'
}

gi_dev_available() {
  apt-cache show libgirepository1.0-dev >/dev/null 2>&1
}

install_system_packages() {
  if ! command -v apt-get >/dev/null 2>&1; then
    echo "apt-get est introuvable. Installez Ruby, GTK 4, PulseAudio et FFmpeg, puis relancez ./install.sh." >&2
    exit 1
  fi
  if [ "$(id -u)" -ne 0 ] && ! command -v sudo >/dev/null 2>&1; then
    echo "sudo est requis pour installer les paquets système." >&2
    exit 1
  fi

  lists_updated=0
  if ! gi_dev_available; then
    as_root apt-get update
    lists_updated=1
  fi
  if ! gi_dev_available; then
    echo "Le paquet libgirepository1.0-dev est introuvable. Il est nécessaire pour compiler la gem gtk4." >&2
    exit 1
  fi

  missing=""
  for pkg in ruby ruby-dev build-essential pkg-config \
    libglib2.0-dev libgirepository1.0-dev libgtk-4-dev libpango1.0-dev \
    libcairo2-dev libpulse-dev ffmpeg; do
    if ! pkg_installed "$pkg"; then
      missing="$missing $pkg"
    fi
  done

  if [ -z "$missing" ]; then
    return
  fi

  echo "Installation des paquets manquants. Le mot de passe administrateur peut être demandé."
  if [ "$lists_updated" -eq 0 ]; then
    as_root apt-get update
  fi
  # shellcheck disable=SC2086
  as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $missing
  hash -r
}

ensure_bundler() {
  gem_bin="$(ruby -e 'print File.join(Gem.user_dir, "bin")')"
  export PATH="${gem_bin}:$PATH"
  if command -v bundle >/dev/null 2>&1 && bundle --version | grep -q ' [4-9][0-9]*\.'; then
    return
  fi
  echo "Installation de Bundler…"
  gem install --user-install --no-document bundler -v 4.0.3
  hash -r
}

mkdir -p "$PREFIX/bin" \
  "$PREFIX/share/applications" \
  "$PREFIX/share/icons/hicolor/scalable/apps" \
  "$CACHE"

if [ ! -f "$PREFIX/share/icons/hicolor/index.theme" ]; then
  cat > "$PREFIX/share/icons/hicolor/index.theme" << 'EOF'
[Icon Theme]
Name=Hicolor
Comment=Fallback icon theme
Hidden=true
Directories=scalable/apps

[scalable/apps]
Size=128
MinSize=1
MaxSize=512
Type=Scalable
Context=Applications
EOF
fi

use_rvm=0
if [ -s "${HOME}/.rvm/scripts/rvm" ]; then
  # shellcheck disable=SC1091
  . "${HOME}/.rvm/scripts/rvm"
  use_rvm=1
fi

install_system_packages

if ! command -v ruby >/dev/null 2>&1; then
  echo "Ruby est introuvable après l'installation des paquets." >&2
  exit 1
fi

ruby -e 'abort "Ruby 3.2 ou plus récent est requis (actuellement #{RUBY_VERSION})." if Gem::Version.new(RUBY_VERSION) < Gem::Version.new("3.2.0")'

if [ "$use_rvm" -eq 0 ]; then
  ensure_bundler
  export BUNDLE_PATH="$BUNDLE_DIR"
  mkdir -p "$BUNDLE_PATH"
else
  if ! command -v bundle >/dev/null 2>&1 || ! bundle --version | grep -q ' [4-9][0-9]*\.'; then
    echo "Installation de Bundler…"
    gem install --no-document bundler -v 4.0.3
    hash -r
  fi
fi

echo "Compilation de la coupure audio…"
gcc -O2 -o "$CACHE/pulse-gate" "$ROOT/ext/pulse-gate.c" -lpulse

echo "Installation des gems…"
( cd "$ROOT" && bundle install )

rm -f "$PREFIX/bin/musique" \
  "$PREFIX/share/applications/local.musique.Player.desktop" \
  "$PREFIX/share/icons/hicolor/scalable/apps/local.musique.Player.svg"

cat > "$PREFIX/bin/rbplay" << EOF
#!/bin/bash
APP_DIR="$ROOT"
if [ -s "\$HOME/.rvm/scripts/rvm" ]; then
  # shellcheck disable=SC1091
  source "\$HOME/.rvm/scripts/rvm"
else
  GEM_BIN="\$(ruby -e 'print File.join(Gem.user_dir, "bin")')"
  export PATH="\$GEM_BIN:\$PATH"
  export BUNDLE_PATH="\$HOME/.local/share/rbplay/bundle"
fi
cd "\$APP_DIR"
exec bundle exec ruby "\$APP_DIR/main.rb" "\$@"
EOF
chmod +x "$PREFIX/bin/rbplay"

cp "$ROOT/assets/rbplay.svg" "$PREFIX/share/icons/hicolor/scalable/apps/${APP_ID}.svg"

cat > "$PREFIX/share/applications/${APP_ID}.desktop" << EOF
[Desktop Entry]
Name=rbplay
Comment=Lecteur audio et vidéo
Exec=$PREFIX/bin/rbplay
Icon=${APP_ID}
Terminal=false
Type=Application
Categories=AudioVideo;Audio;Video;Player;
StartupNotify=true
StartupWMClass=${APP_ID}
EOF

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$PREFIX/share/applications" || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -f "$PREFIX/share/icons/hicolor" || true
fi

echo "rbplay est dans la grille des applications."
