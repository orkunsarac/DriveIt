import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { resolve } from 'node:path'

const source = new URL('../docs/legal_approval_decision.md', import.meta.url)
const target = new URL('../assets/legal/legal_documents.json', import.meta.url)
const titles = {
  kvkk: 'KVKK Aydınlatma Metni', privacy: 'Gizlilik Politikası',
  terms: 'Kullanım Koşulları', consent: 'Açık Rıza Metni',
  deletion: 'Hesap Silme Başvurusu', support: 'Destek / İletişim',
}
export function prepareDraft(markdown) {
  const version = markdown.match(/<!-- candidate-version:([\w.-]+) -->/)?.[1]
  if (!version) throw new Error('candidate_version_missing')
  return {
    schema_version: 1, candidate_version: version, support_email: 'support@driveit.com.tr',
    documents: Object.entries(titles).map(([id, title]) => {
      const start = `<!-- legal:${id}:start -->`, end = `<!-- legal:${id}:end -->`
      if (markdown.split(start).length !== 2 || markdown.split(end).length !== 2 || markdown.indexOf(start) >= markdown.indexOf(end)) throw new Error(`document_markers_invalid:${id}`)
      const body = markdown.split(start)[1].split(end)[0].trim()
      if (!body) throw new Error(`document_body_missing:${id}`)
      return {
        id, title, status: 'pending_legal_review', version: null,
        approval: { reference: null, approved_at: null },
        content_sha256: createHash('sha256').update(body, 'utf8').digest('hex'), body,
      }
    }),
  }
}
export function assertDraftReplacement(existing) {
  if (existing.documents?.some(doc => doc.status !== 'pending_legal_review' || doc.version || doc.approval?.reference || doc.approval?.approved_at)) {
    throw new Error('refuse_to_overwrite_approval')
  }
}
if (process.argv[1] && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  const existing = JSON.parse(readFileSync(target, 'utf8').replace(/^\uFEFF/, ''))
  assertDraftReplacement(existing)
  const prepared = prepareDraft(readFileSync(source, 'utf8'))
  const expected = JSON.stringify(prepared, null, 2) + '\n'
  if (process.argv.includes('--check')) {
    if (JSON.stringify(existing) !== JSON.stringify(prepared)) throw new Error('legal_content_drift')
    console.log('PASS: shared legal draft matches decision file; all approvals remain pending')
  } else {
    writeFileSync(target, expected)
    console.log('Prepared shared draft only; no legal approval or publication')
  }
}
