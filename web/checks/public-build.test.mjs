import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile, readdir } from 'node:fs/promises'

const root = new URL('../dist/', import.meta.url)
const read = path => readFile(new URL(path, root), 'utf8')

test('public artifact excludes portal, credentials, external services and active account pathways', async () => {
  const assets = await readdir(new URL('assets/', root))
  const scripts = await Promise.all(assets.filter(name => name.endsWith('.js')).map(name => read(`assets/${name}`)))
  assert.ok(scripts.length > 0)
  const code = scripts.join('\n')
  assert.match(code, /Tanıtım sayfası/)
  assert.match(code, /başvurusu alınmıyor/)
  assert.doesNotMatch(code, /supabase|service_role|sb_publishable_|sb_secret_|mailto:|delete-account|signInWithPassword|PASSWORD_RECOVERY|\/hesap-silme|\/gizlilik|\/kvkk|\/kullanim-kosullari/i)
  const source = await readFile(new URL('../src/PromoApp.tsx', import.meta.url), 'utf8')
  assert.doesNotMatch(source, /<form|<input|href="https?:|fetch\(|localStorage|sessionStorage/)
  const ids = [...source.matchAll(/\bid="([^"]+)"/g)].map(match => match[1])
  for (const [, anchor] of source.matchAll(/href="#([^"]+)"/g)) assert.ok(ids.includes(anchor), `Missing anchor: ${anchor}`)
})

test('public artifact keeps security headers, local assets and SPA fallback', async () => {
  const headers = await read('_headers')
  assert.match(headers, /connect-src 'none'/)
  assert.match(headers, /form-action 'none'/)
  assert.doesNotMatch(headers, /supabase/)
  assert.match(await read('_redirects'), /^\/\* \/index\.html 200/m)
  const html = await read('index.html')
  assert.match(html, /lang="tr"/)
  for (const [, asset] of html.matchAll(/(?:src|href)="\/(assets\/[^"?]+)"/g)) assert.ok((await readFile(new URL(asset, root))).length > 0)
  for (const asset of ['hero.png', 'world.png']) assert.ok((await readFile(new URL(asset, root))).length > 0)
})
