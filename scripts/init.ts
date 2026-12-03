#!/usr/bin/env bun
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs"
import { join } from "node:path"
import pkg from "../package.json"

const [name, ...rest] = process.argv.slice(2)
if (!name || !/^[A-Za-z][A-Za-z0-9-]*$/.test(name) || rest.some(arg => arg !== "--no-open")) {
  console.error("Usage: effect-swiftui-init MyApp [--no-open] (use letters, digits, or hyphens)")
  process.exit(64)
}

// Never merge a starter into an existing directory.
if (existsSync(name)) {
  console.error(`${name} already exists. Choose a new app directory.`)
  process.exit(1)
}
mkdirSync(name)
process.chdir(name)
const template = join(import.meta.dir, "starter")
const project = `${name}.xcodeproj`
mkdirSync(project)
mkdirSync("src")
copyFileSync(join(template, "App.ts"), "src/App.ts")
copyFileSync(join(template, "Host.swift"), "Host.swift")
copyFileSync(join(template, "App.xcconfig"), "App.xcconfig")
writeFileSync(`${project}/project.pbxproj`, readFileSync(join(template, "project.pbxproj"), "utf8")
  .replaceAll("STARTER_NAME", name).replaceAll("STARTER_VERSION", pkg.version))
writeFileSync("package.json", JSON.stringify({
  name: name.toLowerCase(), private: true, type: "module",
  dependencies: { [pkg.name]: pkg.version, effect: pkg.devDependencies.effect, "@effect/ui": pkg.dependencies["@effect/ui"] }
}, null, 2) + "\n")
writeFileSync(".gitignore", "node_modules/\n.bun-path\nxcuserdata/\nDerivedData/\n")
writeFileSync(".bun-path", process.execPath + "\n")
const install = Bun.spawnSync([process.execPath, "install", "--ignore-scripts"], { stdio: ["inherit", "inherit", "inherit"] })
if (install.exitCode !== 0) {
  console.error(`Project created. To retry: cd ${name} && bun install --ignore-scripts`)
  process.exit(install.exitCode || 1)
}
console.log(`Edit ${name}/src/App.ts. Open ${name}/${project}, select My Mac or an iPhone simulator, and press Run.`)
if (process.platform === "darwin" && !rest.includes("--no-open")) {
  process.exit(Bun.spawnSync(["open", project], { stderr: "inherit" }).exitCode)
}
