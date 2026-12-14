#!/bin/sh
# Installe rbplay dans la session : lanceur GNOME, icône, commande rbplay.
set -eu

ROOT="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
APP_ID="local.rbplay.Player"
PREFIX="${HOME}/.local"
CACHE="${HOME}/.cache/musique"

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

if [ -s "${HOME}/.rvm/scripts/rvm" ]; then
  # shellcheck disable=SC1091
  . "${HOME}/.rvm/scripts/rvm"
fi

if command -v gcc >/dev/null 2>&1; then
  gcc -O2 -o "$CACHE/pulse-gate" "$ROOT/ext/pulse-gate.c" -lpulse
fi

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
