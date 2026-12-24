set -euo pipefail
mkdir -p voice
cd voice
fetch() {
  if [ ! -f "$2" ]; then curl -fL --retry 3 "https://github.com/k2-fsa/sherpa-onnx/releases/download/$1/$2" -o "$2"; fi
  echo "$3  $2" | shasum -a 256 -c -
  tar xjf "$2"
}
fetch v1.12.20 sherpa-onnx-v1.12.20-ios.tar.bz2 1afdc4175326411522c575b6774a62b8fd37201cdb8a9850af2faff459b9b145
fetch tts-models kokoro-en-v0_19.tar.bz2 912804855a04745fa77a30be545b3f9a5d15c4d66db00b88cbcd4921df605ac7
find . -path '*/ios-arm64/*.a' -o -name c-api.h
ls kokoro-en-v0_19
