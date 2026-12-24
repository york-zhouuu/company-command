set -eu
for f in "$@"; do
  xcrun clang++ -std=c++17 -O3 -fobjc-arc -fblocks -dynamiclib -framework CoreML -framework Accelerate -framework Foundation "$f.mm" -o "$ANE_CACHE/$f.dylib"
done
