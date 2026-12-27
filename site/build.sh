#!/bin/zsh
# Builds the web page into ../docs, which GitHub Pages serves at benskaa.github.io/hands-off.
# Needs nothing installed: three.js and esbuild are downloaded once into .cache, checked against fixed checksums.
set -e
cd "$(dirname "$0")"
ARCH=x64; ESHA=HQ9ka4Kx21qHXwtlTUVbKJOAnmG1ipXhdWTmNXiPzPfWKpXqASVcWdnf2bnL73wgjNrFXAa3yYvBSd9pzfEIpA==
[[ "$(uname -m)" == arm64 ]] && ARCH=arm64 && ESHA=N3zl+lxHCifgIlcMUP5016ESkeQjLj/959RxxNYIthIg+CQHInujFuXeWbWMgnTo4cp5XVHqFPmpyu9J65C1Yg==
get() { # name, url, sha512
  [[ -d ".cache/$1" ]] && return
  local T="$(mktemp -d)"; curl -fsSL -o "$T/p.tgz" "$2"
  [[ "$(openssl dgst -sha512 -binary "$T/p.tgz" | base64 | tr -d '\n')" == "$3" ]] || { echo "Wrong checksum: $2"; exit 1; }
  tar xf "$T/p.tgz" -C "$T"; mkdir -p "$(dirname ".cache/$1")"; mv "$T/package" ".cache/$1"; rm -r "$T"
}
get three https://registry.npmjs.org/three/-/three-0.188.0.tgz GaivmqgAanchd5Jcw3qV2BY6HwWjkJsYDIuG7MHFNAiVFqrJJjgUtZR+wfCNNIfoWb7pFGcI5nywzfeyvCamYg==
get esbuild-$ARCH https://registry.npmjs.org/@esbuild/darwin-$ARCH/-/darwin-$ARCH-0.25.12.tgz $ESHA

NODE_PATH=.cache .cache/esbuild-$ARCH/bin/esbuild src/main.js --bundle --minify --format=iife --target=safari16,chrome111,firefox121 --log-level=warning --outfile=../docs/app.js
mkdir -p ../docs/fonts
cp index.html style.css assets/hand.bin ../docs/
cp assets/title.ttf assets/*OFL.txt ../Fonts/* ../docs/fonts/
echo "Built ../docs"
