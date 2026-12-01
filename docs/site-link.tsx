import type { ReactNode } from 'react'

// Crossing between independent Holocron sites needs a document navigation,
// even though GitHub Pages serves both builds from the same origin.
export function SiteLink({ href, children }: { href: string; children: ReactNode }) {
  return <a href={href} style={{ color: 'var(--primary)', textDecoration: 'underline' }}>{children}</a>
}
