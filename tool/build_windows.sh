#!/usr/bin/env bash
# Builds the Windows app and its installer from WSL.
#
# The Windows toolchain cannot build from the WSL filesystem, so the project is
# mirrored to a folder on C: and built there with the Windows Flutter SDK.
# Result: dist/TameioSetup-<version>.exe
#
# Needs on Windows: Flutter, Visual Studio (Desktop development with C++),
# Inno Setup 6 and Developer Mode (symlinks for plugins).
#
#   tool/build_windows.sh            analyze, test, build, installer
#   tool/build_windows.sh --no-test  skip analyze and tests
set -euo pipefail

cd "$(dirname "$0")/.."
REPO=$PWD

win() { cmd.exe /c "$@" 2>&1 | tr -d '\r'; return "${PIPESTATUS[0]}"; }
winvar() { (cd /mnt/c && cmd.exe /c "echo %$1%" 2>/dev/null | tr -d '\r'); }

USERPROFILE_WIN=$(winvar USERPROFILE)
WORK_WIN=${TAMEIO_BUILD_DIR:-$USERPROFILE_WIN\\tameio-build}
WORK=$(wslpath "$WORK_WIN")
FLUTTER=${FLUTTER_BAT:-$(cd /mnt/c && cmd.exe /c "where flutter.bat" 2>/dev/null | tr -d '\r' | head -1)}
[ -n "$FLUTTER" ] || { echo "flutter.bat not found on the Windows PATH (set FLUTTER_BAT)"; exit 1; }
ISCC=$(ls "$(wslpath "$(winvar LOCALAPPDATA)")/Programs/Inno Setup 6/ISCC.exe" \
          "/mnt/c/Program Files (x86)/Inno Setup 6/ISCC.exe" 2>/dev/null | head -1 || true)
[ -n "$ISCC" ] || { echo "Inno Setup 6 (ISCC.exe) not found"; exit 1; }

VERSION=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)

for t in nbg_payments_template.xltx alpha_payments_template.xlsx; do
  [ -f "assets/templates/$t" ] || echo "WARNING: assets/templates/$t is missing; that bank's export will not work."
done

echo "== Mirror to $WORK_WIN"
mkdir -p "$WORK"
rsync -a --delete \
  --exclude .git/ --exclude build/ --exclude .dart_tool/ --exclude dist/ \
  --exclude windows/flutter/ephemeral/ --exclude '*.pdf' --exclude 'example-iso*' \
  "$REPO"/ "$WORK"/

cd "$WORK"
win "$FLUTTER pub get"
if [ "${1:-}" != "--no-test" ]; then
  win "$FLUTTER analyze"
  win "$FLUTTER test"
fi
echo "== Build"
win "$FLUTTER build windows --release"

RELEASE="$WORK/build/windows/x64/runner/Release"
[ -f "$RELEASE/tameio.exe" ] || { echo "Build output not found: $RELEASE"; exit 1; }

# Ship the VC++ runtime next to the exe, so target PCs need no redistributable.
CRT=$(ls -d "/mnt/c/Program Files"*/"Microsoft Visual Studio"/*/*/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT 2>/dev/null | sort -V | tail -1 || true)
[ -n "$CRT" ] || CRT=/mnt/c/Windows/System32
for dll in msvcp140.dll vcruntime140.dll vcruntime140_1.dll; do
  cp -f "$CRT/$dll" "$RELEASE/"
done

echo "== Installer"
mkdir -p "$WORK/dist"
"$ISCC" /Qp "/DAppVersion=$VERSION" "/DSourceDir=$WORK_WIN\\build\\windows\\x64\\runner\\Release" \
  "/DOutputDir=$WORK_WIN\\dist" "$WORK_WIN\\installer\\tameio.iss" | tr -d '\r'

mkdir -p "$REPO/dist"
cp "$WORK/dist/TameioSetup-$VERSION.exe" "$REPO/dist/"
echo "== Done: dist/TameioSetup-$VERSION.exe (unpacked app: $WORK_WIN\\build\\windows\\x64\\runner\\Release)"
