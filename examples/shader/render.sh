#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/../.."
compiler="$PWD/build/marvin"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/shaders"
cp examples/vk_renderer/{offscreen.marv,renderer.marv,texture.png} "$tmp"
cp examples/vk_renderer/shaders/instances.comp.spv "$tmp/shaders"
args=()
output=build/gradient.png
if (( $# )); then
    if (( $# != 2 )) || [[ $1 != --watch ]]; then
        echo "usage: bash examples/shader/render.sh [--watch uv|color]" >&2
        exit 2
    fi
    args=(-g --watch "$2")
    output=build/gradient-watch.png
fi
"$compiler" shader examples/shader/gradient.marv --vertex vertex --fragment fragment "${args[@]}" -o "$tmp/shaders/scene"
if command -v spirv-val >/dev/null; then
    for stage in vert frag; do spirv-val --target-env vulkan1.0 "$tmp/shaders/scene.$stage.spv"; done
fi
(cd "$tmp" && "$compiler" run offscreen.marv)
cp "$tmp/vk_renderer.png" "$output"
echo "Saved $output"
