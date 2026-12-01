import { copyFile, cp, glob, mkdir, writeFile } from 'node:fs/promises'
import { dirname, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { createBuilder } from 'vite'

const subsite = process.argv[2] ?? ''
const root = import.meta.dirname
process.chdir(join(root, subsite))
const site = new URL(`${subsite}${subsite && '/'}`, 'https://tanvesh01.github.io/effect-swiftui/')
const builder = await createBuilder({ configFile: join(root, 'vite.config.ts'), base: site.pathname })
await builder.buildApp()

// Render with the built Holocron/Spiceflow server, without binding a port.
// This is the same rendering mode Spiceflow uses for its staticPage routes.
globalThis.__SPICEFLOW_PRERENDER = true
const { fetchHandler } = await import(pathToFileURL(resolve('dist/ssr/index.js')))
const out = 'dist/client'
async function exportRoute(url, file, type) {
  const response = await fetchHandler(new Request(url, { headers: { 'x-react-server-render-mode': 'prerender' } }))
  if (!response.ok || !response.headers.get('content-type')?.startsWith(type)) {
    throw new Error(`Cannot export ${url}: ${response.status} ${response.headers.get('content-type')}`)
  }
  const dest = join(out, file)
  await mkdir(dirname(dest), { recursive: true })
  await writeFile(dest, new Uint8Array(await response.arrayBuffer()))
}

for await (const mdx of glob(['index.mdx', 'docs/**/*.mdx'])) {
  const slug = mdx.slice(0, -4)
  const home = slug === 'index'
  const page = new URL(home ? site.pathname.slice(0, -1) : slug, site)
  // Pages serves foo.html at /foo; foo/index.html would redirect to /foo/
  // and make the hydrated route and “Copy page as Markdown” URL disagree.
  await exportRoute(page, `${slug}.html`, 'text/html')
  await exportRoute(`${page}?__rsc`, home ? '.rsc' : `${slug}.rsc`, 'text/x-component')
  for (const ext of ['md', 'mdx']) {
    const file = `${slug}.${ext}`
    await exportRoute(new URL(file, site), file, 'text/markdown')
  }
}
for (const [file, type] of Object.entries({
  'sitemap.xml': 'application/xml', 'llms.txt': 'text/markdown', 'llms-full.txt': 'text/markdown', 'docs.zip': 'application/zip',
})) {
  await exportRoute(new URL(file, site), file, type)
}
await writeFile(join(out, '.nojekyll'), '')

if (subsite) {
  const current = join(root, 'dist/client')
  await cp(out, join(current, subsite), { recursive: true })

  // Compatibility URLs belong to the Pages artifact, not to either Holocron
  // navigation tree (which also feeds search and the agent downloads).
  const oldNotebook = 'kestrel-workspace'
  for await (const mdx of glob('docs/**/*.mdx')) {
    const slug = mdx.slice(0, -4)
    const legacy = slug === 'docs/examples/travel-notebook' ? `docs/examples/${oldNotebook}` : slug
    const target = new URL(slug, site)
    const dest = join(current, legacy)
    await mkdir(dirname(dest), { recursive: true })
    await writeFile(`${dest}.html`, `<!doctype html><meta charset="utf-8"><title>AppKit 0.2.x archive</title>
<meta name="robots" content="noindex"><link rel="canonical" href="${target}">
<script>location.replace(${JSON.stringify(target.pathname)} + location.search + location.hash)</script>
<meta http-equiv="refresh" content="0; url=${target.pathname}"><a href="${target.pathname}">Read this page in the AppKit 0.2.x archive</a>`)
    for (const ext of ['md', 'mdx']) {
      await writeFile(`${dest}.${ext}`, `This page moved to the [AppKit 0.2.x archive](${target}.${ext}).\n`)
    }
    await copyFile(join(out, `${slug}.rsc`), `${dest}.rsc`)
  }
  for await (const image of glob('images/*', { cwd: 'public' })) {
    await copyFile(join(out, image), join(current, image.replace('travel-notebook-workspace.', `${oldNotebook}.`)))
  }
}
