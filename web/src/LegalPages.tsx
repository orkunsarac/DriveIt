import { Link } from 'react-router-dom'
import { deletionSupportEmail, deletionSupportHref } from './auth'
import legalBundle from '../../assets/legal/legal_documents.json'

export type LegalPageId = 'privacy' | 'kvkk' | 'terms' | 'contact'
type DocumentId = 'privacy' | 'kvkk' | 'terms' | 'deletion' | 'support'

export function LegalDocumentBody({ id }: { id: DocumentId }) {
  const document = legalBundle.documents.find(item => item.id === id)!
  // Approval comes from Android's content package, never a web-only flag.
  const approved = document.status === 'approved' && !!document.version &&
    !!document.approval.reference && !!document.approval.approved_at &&
    !document.body.includes('[KARAR ')
  return <div className="page-body">
    <p className="draft-banner"><strong>{approved ? `Onaylı sürüm: ${document.version}` : 'TASLAK — HUKUKİ İNCELEME BEKLİYOR; YÜRÜRLÜKTE DEĞİLDİR.'}</strong></p>
    <p className="note">İçerik adayı: {legalBundle.candidate_version} · Belge: {document.id} · İçerik SHA-256: {document.content_sha256}</p>
    {document.body.split('\n\n').map((paragraph, index) => <p style={{ whiteSpace: 'pre-line' }} key={index}>{paragraph}</p>)}
  </div>
}

export function LegalPage({ id }: { id: LegalPageId }) {
  const documentId = id === 'contact' ? 'support' : id
  const document = legalBundle.documents.find(item => item.id === documentId)!
  return <section className="page wrap legal-page">
    <div className="eyebrow orange">{id === 'contact' ? 'DESTEK / İLETİŞİM' : 'HUKUKİ İNCELEME BEKLİYOR'}</div>
    <h1>{document.title}</h1>
    {id === 'contact' && deletionSupportEmail && <p><a href={`mailto:${deletionSupportEmail}`}>{deletionSupportEmail}</a></p>}
    <LegalDocumentBody id={documentId}/>
    <p><Link to="/hesap-silme">Hesap silme başvurusu →</Link></p>
    {id === 'contact' && deletionSupportHref && <p><a href={deletionSupportHref}>Silme talebi e-postası oluştur →</a></p>}
  </section>
}
