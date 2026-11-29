import { execFileSync } from "node:child_process"
import { copyFileSync, mkdirSync, writeFileSync } from "node:fs"
import { join, resolve } from "node:path"
import { fileURLToPath } from "node:url"

const root = fileURLToPath(new URL("../../", import.meta.url))
process.chdir(root)
const apps = [
  ["counter", "Counter", 430, 330],
  ["counters", "Counters", 600, 460],
  ["uploads", "Uploads", 650, 455],
  ["routing", "Routing", 950, 640],
  ["file-preview", "File Preview", 690, 480],
  ["auth", "Auth", 680, 520],
  ["domains", "Domains", 950, 640],
  ["virtual-list", "Virtual List", 775, 590]
]
const run = (cmd, args) => execFileSync(cmd, args, { stdio: "inherit" })
const swift = ["build", "-c", "debug", "--product", "EffectCounter"]
run("swift", swift)
const bin = execFileSync("swift", [...swift, "--show-bin-path"], { encoding: "utf8" }).trim()
const out = resolve("dist/gallery")
for (const [id, name, width, height] of apps) {
  const bundle = join(out, `${name}.app`)
  const contents = join(bundle, "Contents")
  const mac = join(contents, "MacOS")
  const resources = join(contents, "Resources")
  mkdirSync(mac, { recursive: true })
  mkdirSync(resources, { recursive: true })
  run("bun", ["build", `examples/gallery/${id}.ts`, "--target=browser", "--format=iife", "--conditions=production", "--minify", `--outfile=${resources}/app.js`])
  copyFileSync(join(bin, "EffectCounter"), join(mac, "EffectCounter"))
  copyFileSync("examples/gallery/LICENSE.upstream", join(resources, "Effect-UI-LICENSE.txt"))
  const info = {
    CFBundleIdentifier: `org.effectappkit.gallery.${id}`, CFBundleExecutable: "EffectCounter", CFBundlePackageType: "APPL",
    CFBundleName: name, CFBundleDisplayName: name, CFBundleVersion: "1", CFBundleShortVersionString: "1.0", LSMinimumSystemVersion: "14.0",
    GalleryWidth: width, GalleryHeight: height
  }
  const plist = join(contents, "Info.plist")
  writeFileSync(plist, JSON.stringify(info))
  run("plutil", ["-convert", "xml1", plist])
  run("codesign", ["--force", "--sign", "-", bundle])
  console.log(bundle)
}
