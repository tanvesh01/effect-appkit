#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/app" "$root/dist"
archive=$(npm pack --silent --ignore-scripts --pack-destination "$scratch")
cp src/counter.ts "$scratch/app/counter.ts"
cp Tests/compatibility/reading-column.ts "$scratch/app/reading-column.ts"
cp Tests/compatibility/record-editor.ts "$scratch/app/record-editor.ts"
bun -e 'const p = await Bun.file("package.json").json(); console.log(JSON.stringify({private:true,scripts:{start:"effect-swiftui-bundle-hot counter.ts ../bootstrap.js"},dependencies:{"effect-swiftui":"file:../"+process.argv[1],effect:p.devDependencies.effect,"@effect/ui":p.dependencies["@effect/ui"]}}))' "$archive" > "$scratch/app/package.json"
cd "$scratch/app"
bun install --ignore-scripts
# Compile the shipped starter with only the dependencies available to a consumer.
mkdir src
cp node_modules/effect-swiftui/scripts/starter/App.ts src/App.ts
SRCROOT="$PWD" SCRIPT_OUTPUT_FILE_0="$scratch/App.js" sh node_modules/effect-swiftui/scripts/starter/bundle.sh
test -s "$scratch/App.js"
if bun run effect-swiftui-init src --no-open; then echo 'Starter overwrote an existing directory' >&2; exit 1; fi
bun build reading-column.ts --target=browser --format=iife --conditions=production --minify --outfile="$root/dist/packed-column.js"
bun build record-editor.ts --target=browser --format=iife --conditions=production --minify --outfile="$root/dist/packed-record-editor.js"
NODE_ENV=development bun start
cp ../bootstrap.js "$root/dist/packed-hot.js"
bun build counter.ts --target=browser --format=cjs --packages=external \
    --banner='globalThis.__suReload((require, module) => {' --footer='});' --outfile="$root/dist/packed-counter.js"
