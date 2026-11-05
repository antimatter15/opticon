#!/bin/bash
# Builds Vendor/WebRTCAPM.xcframework: WebRTC's audio processing module (AEC3 echo cancellation,
# noise suppression) from freedesktop.org's webrtc-audio-processing, statically linked with the
# Abseil parts it needs and Opticon's small C wrapper (Vendor/WebRTCAPM/opticon_apm.{h,cc}), for
# arm64 and x86_64. Used for meeting captions: removes the speakers' sound from the microphone.
#
#   ./scripts/build-webrtc-apm.sh           build if Vendor/WebRTCAPM.xcframework is missing
#   ./scripts/build-webrtc-apm.sh --force   rebuild
#
# Sources are pinned: webrtc-audio-processing by git commit, Abseil by the SHA-256 in its Meson
# wrap. Needs git, python3 and Xcode's command line tools; Meson and Ninja are installed into a
# private virtualenv under build/deps. Takes a few minutes the first time.
set -euo pipefail
cd "$(dirname "$0")/.."

APM_REPO=https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing.git
APM_COMMIT=d0569cfa50c1858ee279d77b3fc8870be6902441   # v2.1+ (2025-11-10)
OUT=Vendor/WebRTCAPM.xcframework
WORK=build/deps/webrtc-apm
MIN_MACOS=14.0

if [ "${1:-}" != "--force" ] && [ -d "$OUT" ]; then exit 0; fi
echo "Building WebRTC audio processing (first time takes a few minutes)…"
mkdir -p "$WORK"
WORK=$(cd "$WORK" && pwd)

# Meson + Ninja, pinned, in a private virtualenv.
if [ ! -x "$WORK/venv/bin/meson" ]; then
  python3 -m venv "$WORK/venv"
  "$WORK/venv/bin/pip" install --quiet "meson==1.9.1" "ninja==1.13.0"
fi
export PATH="$WORK/venv/bin:$PATH"

# Source at the pinned commit.
if [ ! -d "$WORK/src/.git" ]; then
  git clone --quiet "$APM_REPO" "$WORK/src"
fi
git -C "$WORK/src" fetch --quiet origin "$APM_COMMIT" 2>/dev/null || true
git -C "$WORK/src" checkout --quiet --detach "$APM_COMMIT"
[ "$(git -C "$WORK/src" rev-parse HEAD)" = "$APM_COMMIT" ] || { echo "webrtc-audio-processing: wrong commit" >&2; exit 1; }

libs=()
for arch in arm64 x86_64; do
  cpu=$arch; family=$arch
  [ "$arch" = arm64 ] && { cpu=aarch64; family=aarch64; }
  cross="$WORK/cross-$arch.ini"
  flags="'-arch', '$arch', '-mmacosx-version-min=$MIN_MACOS'"
  cat > "$cross" <<EOF
[binaries]
c = 'clang'
cpp = 'clang++'
objc = 'clang'
ar = 'ar'
strip = 'strip'

[built-in options]
c_args = [$flags]
cpp_args = [$flags]
c_link_args = [$flags]
cpp_link_args = [$flags]

[host_machine]
system = 'darwin'
cpu_family = '$family'
cpu = '$cpu'
endian = 'little'
EOF
  b="$WORK/build-$arch"
  if [ ! -f "$b/build.ninja" ]; then
    meson setup "$b" "$WORK/src" --cross-file "$cross" --default-library=static --buildtype=release \
      -Db_ndebug=true --force-fallback-for=abseil-cpp >/dev/null
  fi
  ninja -C "$b" >/dev/null

  # The wrapper, compiled against the same headers.
  absl=$(find "$WORK/src/subprojects" -maxdepth 1 -type d -name 'abseil-cpp-*' | head -1)
  clang++ -std=c++17 -O2 -arch "$arch" -mmacosx-version-min=$MIN_MACOS -fvisibility=hidden \
    -DWEBRTC_POSIX -DWEBRTC_MAC -DNDEBUG \
    -I "$WORK/src/webrtc" -I "$absl" -I Vendor/WebRTCAPM \
    -c Vendor/WebRTCAPM/opticon_apm.cc -o "$b/opticon_apm.o"

  # One static library: the wrapper, the audio processing module and the Abseil parts it uses.
  archives=$(find "$b" -name '*.a' ! -name 'libOpticonAPM.a' | sort)
  # shellcheck disable=SC2086
  libtool -static -no_warning_for_no_symbols -o "$b/libOpticonAPM.a" "$b/opticon_apm.o" $archives
  libs+=("$b/libOpticonAPM.a")
done

lipo -create "${libs[@]}" -output "$WORK/libOpticonAPM.a"
rm -rf "$WORK/headers" "$OUT"
mkdir -p "$WORK/headers"
cp Vendor/WebRTCAPM/opticon_apm.h Vendor/WebRTCAPM/module.modulemap "$WORK/headers/"
xcodebuild -create-xcframework -library "$WORK/libOpticonAPM.a" -headers "$WORK/headers" -output "$OUT" >/dev/null
echo "Built $OUT ($(du -sh "$WORK/libOpticonAPM.a" | cut -f1) universal static library)"
