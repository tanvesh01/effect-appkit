#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/app" "$root/dist"
archive=$(npm pack --silent --ignore-scripts --pack-destination "$scratch")
cp src/counter.ts "$scratch/app/counter.ts"
bun -e 'const p = await Bun.file("package.json").json(); console.log(JSON.stringify({private:true,scripts:{start:"effect-swiftui-bundle-hot counter.ts ../bootstrap.js"},dependencies:{"effect-swiftui":"file:../"+process.argv[1],effect:p.devDependencies.effect,"@effect/ui":p.dependencies["@effect/ui"]}}))' "$archive" > "$scratch/app/package.json"
cd "$scratch/app"
bun install --ignore-scripts
NODE_ENV=development bun start
cp ../bootstrap.js "$root/dist/packed-hot.js"
bun build counter.ts --target=browser --format=cjs --packages=external \
    --banner='globalThis.__suReload((require, module) => {' --footer='});' --outfile="$root/dist/packed-counter.js"
