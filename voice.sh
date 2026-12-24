set -euo pipefail
mkdir -p voice
cd voice
fetch() {
  if [ ! -f "$2" ]; then curl -fL --retry 3 "https://github.com/k2-fsa/sherpa-onnx/releases/download/$1/$2" -o "$2"; fi
  echo "$3  $2" | shasum -a 256 -c -
  tar xjf "$2"
}
fetch v1.12.39 sherpa-onnx-v1.12.39-ios.tar.bz2 0a173802a5999f97bcf8cdfee320ec69d70f469405beab1c4e44ab08af23b15a
find . -path '*/ios-arm64/*.a' -o -name c-api.h
