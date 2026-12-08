import test from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createHash } from 'node:crypto'
import { prepareDraft, assertDraftReplacement } from '../../tool/prepare_legal_content.mjs'
import viteConfig from '../vite.config.js'

const decision = await readFile(new URL('../../docs/legal_approval_decision.md', import.meta.url), 'utf8')
const catalog = JSON.parse(await readFile(new URL('../../assets/legal/legal_documents.json', import.meta.url), 'utf8'))

test('all shared bodies and fingerprints exactly match the single review source', () => {
  assert.deepEqual(catalog, prepareDraft(decision))
  assert.equal(catalog.documents.length, 6)
  for (const document of catalog.documents) {
    assert.equal(document.content_sha256, createHash('sha256').update(document.body, 'utf8').digest('hex'))
    assert.equal(document.status, 'pending_legal_review')
    assert.equal(document.version, null)
    assert.deepEqual(document.approval, { reference: null, approved_at: null })
  }
})
test('draft preparation refuses loss of any existing approval', () => {
  assert.doesNotThrow(() => assertDraftReplacement(catalog))
  for (const change of [{ status: 'approved' }, { version: '1' }, { approval: { reference: 'review' } }, { approval: { approved_at: '2026-11-04' } }]) {
    assert.throws(() => assertDraftReplacement({ documents: [{ ...catalog.documents[0], ...change }] }), /refuse_to_overwrite_approval/)
  }
})
test('missing, duplicate and empty document blocks fail closed', () => {
  assert.throws(() => prepareDraft(decision.replace('<!-- legal:kvkk:start -->', '')), /document_markers_invalid/)
  assert.throws(() => prepareDraft(decision + '\n<!-- legal:kvkk:start -->'), /document_markers_invalid/)
  assert.throws(() => prepareDraft(decision.replace('<!-- legal:kvkk:start -->', '<!-- swap -->').replace('<!-- legal:kvkk:end -->', '<!-- legal:kvkk:start -->').replace('<!-- swap -->', '<!-- legal:kvkk:end -->')), /document_markers_invalid/)
  assert.throws(() => prepareDraft(decision.replace(/<!-- legal:kvkk:start -->[\s\S]*?<!-- legal:kvkk:end -->/, '<!-- legal:kvkk:start --><!-- legal:kvkk:end -->')), /document_body_missing/)
})
test('mailbox and identity process never ask for passwords or promise immediate erasure', () => {
  assert.equal(catalog.support_email, 'support@driveit.com.tr')
  const deletion = catalog.documents.find(doc => doc.id === 'deletion').body
  assert.ok(deletion.includes('gönderici başlığına güvenerek silme yapmaz'))
  assert.ok(deletion.includes('e-postaya eklemeyin'))
  assert.ok(deletion.includes('Auth hesabı en son'))
  assert.ok(deletion.includes('beklemede kalır'))
  assert.ok(deletion.includes('Yerel cihaz sürüş arşivi otomatik olarak silinmez'))
})
test('portal entry is selected before module discovery; public default stays promotional', () => {
  const html = '<script type="module" src="/src/PromoApp.tsx"></script>'
  const reviewHook = viteConfig({ mode: 'portal' }).plugins[0].transformIndexHtml
  assert.equal(reviewHook.order, 'pre')
  assert.ok(reviewHook.handler(html).includes('/src/main.tsx'))
  assert.equal(viteConfig({ mode: 'production' }).plugins[0].transformIndexHtml.handler(html), html)
})
