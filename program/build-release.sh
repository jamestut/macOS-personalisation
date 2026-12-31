#!/bin/zsh
# Builds the universal release binary at program/dist/personalise.
set -eu
cd "${0:A:h}"

rm -rf dist
mkdir dist
# One architecture at a time, to keep the load on the computer low.
for arch in arm64 x86_64; do
    swift build -c release --arch "$arch" --scratch-path ".build/release-$arch"
    cp "$(swift build -c release --arch "$arch" --scratch-path ".build/release-$arch" --show-bin-path)/personalise" "dist/personalise-$arch"
done
lipo -create dist/personalise-arm64 dist/personalise-x86_64 -output dist/personalise
rm dist/personalise-arm64 dist/personalise-x86_64

# Stripping invalidates the signature, so sign last. Apple silicon needs at least an ad-hoc one.
strip -Sx dist/personalise
codesign --force --sign - --identifier local.macos-personalisation dist/personalise
codesign --verify --strict dist/personalise
lipo -info dist/personalise
