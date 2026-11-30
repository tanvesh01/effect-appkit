import { glob, mkdir, writeFile } from 'node:fs/promises'
import { dirname, join } from 'node:path'
import { createBuilder } from 'vite'

const site = new URL('https://tanvesh01.github.io/effect-swiftui/')
const builder = await createBuilder({ base: site.pathname })
await builder.buildApp()

// Render with the built Holocron/Spiceflow server, without binding a port.
// This is the same rendering mode Spiceflow uses for its staticPage routes.
globalThis.__SPICEFLOW_PRERENDER = true
const { fetchHandler } = await import('./dist/ssr/index.js')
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
