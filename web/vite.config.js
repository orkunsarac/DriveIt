import { defineConfig } from 'vite'
import { writeFileSync } from 'node:fs'
import { resolve } from 'node:path'

// Public builds use a separate entry graph: portal/Auth code is not shipped.
// The existing portal is retained for future, separately approved activation.
export default defineConfig(({ mode }) => {
  let outputDirectory
  return {
    plugins: [{
      name: 'driveit-public-presentation',
      configResolved(config) { outputDirectory = resolve(config.root, config.build.outDir) },
      transformIndexHtml: {
        // Entry replacement must precede Vite's module-graph construction.
        order: 'pre',
        handler(html) {
          return mode === 'portal' ? html.replace('/src/PromoApp.tsx', '/src/main.tsx') : html
        },
      },
      closeBundle() {
        if (mode === 'portal') return
        writeFileSync(resolve(outputDirectory, '_headers'), `/*
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=()
  X-Frame-Options: DENY
  Content-Security-Policy: default-src 'self'; base-uri 'none'; object-src 'none'; frame-ancestors 'none'; form-action 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self'; connect-src 'none'; upgrade-insecure-requests
`)
      },
    }],
  }
})
