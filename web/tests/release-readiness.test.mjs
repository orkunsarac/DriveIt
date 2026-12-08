import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'

const read = path => readFile(new URL(path, import.meta.url), 'utf8')

test('web Auth is exact-target and explicit opt-in only', async () => {
  const auth = await read('../src/auth.ts')
  assert.match(auth, /approvedRef === verifiedProdRef/)
  assert.match(auth, /VITE_AUTH_ENABLED === 'true'/)
  assert.match(auth, /VITE_SUPABASE_PUBLISHABLE_KEY/)
  assert.match(auth, /url === PROD_URL/)
  assert.doesNotMatch(auth, /p0AuthLocked/)
  assert.match(auth, /VITE_PASSWORD_RESET_ENABLED === 'true'/)
  assert.match(auth, /VITE_ACCOUNT_DELETION_ENABLED === 'true'/)
})

test('external deletion calls the existing owner/password/receipt protected function', async () => {
  const page = await read('../src/DeletionRequest.tsx')
  assert.match(page, /functions\/v1\/delete-account/)
  assert.match(page, /expectedOwner: receipt\.owner/)
  assert.match(page, /confirm: 'DELETE_MY_ACCOUNT'/)
  assert.match(page, /sessionStorage\.setItem\(receiptKey/)
  assert.match(page, /crypto\.getRandomValues/)
  assert.match(page, /session\.user\.id !== receipt\.owner/)
  assert.match(page, /state === 'blocked'/)
  assert.doesNotMatch(page, /localStorage|console\.(log|error)|driveit\.osaracx@gmail\.com|mailto:/i)
})

test('external deletion support uses the verified mailbox, validates overrides, and carries no credentials', async () => {
  const auth = await read('../src/auth.ts')
  const app = await read('../src/main.tsx')
  assert.match(auth, /VITE_ACCOUNT_DELETION_EMAIL/)
  assert.match(auth, /legalBundle.support_email/)
  assert.match(auth, /deletionSupportHref/)
  assert.match(auth, /encodeURIComponent\('DriveIt hesap silme talebi'\)/)
  assert.match(app, /deletionSupportHref/)
  assert.match(app, /Kimliğin doğrulanmadan işlem başlatılmaz/)
  assert.match(app, /Parolanı, doğrulama kodunu, receipt bilgisini/)
  assert.doesNotMatch(auth + app, /mailto:[^\s"']+\?[^\s"']*(?:password|token|receipt|gps)/i)
})

test('legal pages use the shared Android bundle and remain plainly unapproved', async () => {
  const legal = await read('../src/LegalPages.tsx')
  const app = await read('../src/main.tsx')
  assert.match(legal, /HUKUKİ İNCELEME BEKLİYOR/)
  assert.match(legal, /assets\/legal\/legal_documents.json/)
  assert.match(legal, /candidate_version/)
  assert.match(legal, /content_sha256/)
  assert.match(legal, /YÜRÜRLÜKTE DEĞİLDİR/)
  assert.match(app, /LegalDocumentBody id="deletion"/)
  for (const path of ['/gizlilik', '/kvkk', '/kullanim-kosullari', '/hesap-silme']) assert.ok(app.includes(path))
  assert.doesNotMatch(legal + app, /driveit\.osaracx@gmail\.com/i)
})

test('static hosting package preserves SPA routes and browser security headers', async () => {
  const redirects = await read('../public/_redirects')
  const headers = await read('../public/_headers')
  assert.match(redirects, /^\/\* \/index\.html 200/m)
  assert.match(headers, /Content-Security-Policy:/)
  assert.match(headers, /frame-ancestors 'none'/)
  assert.match(headers, /X-Content-Type-Options: nosniff/)
  assert.match(headers, /Permissions-Policy: camera=\(\), microphone=\(\), geolocation=\(\)/)
})
