import { useEffect, useState, type FormEvent } from 'react'
import type { Session } from '@supabase/supabase-js'
import { approvedProdUrl, deletionEnabled, publishableKey, supabase } from './auth'

type Receipt = { owner: string; requestId: string; receiptToken: string; endpoint: string }
type DeletionState = 'idle' | 'submitting' | 'pending' | 'completed' | 'blocked' | 'failed'
const receiptKey = 'driveit.account-deletion.v1'
const requestIdPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
const receiptPattern = /^[0-9a-f]{64}$/

function loadReceipt(): Receipt | null {
  try {
    const value = sessionStorage.getItem(receiptKey)
    if (!value) return null
    const receipt = JSON.parse(value) as Partial<Receipt>
    if (receipt.endpoint !== approvedProdUrl || !receipt.owner ||
        typeof receipt.requestId !== 'string' || !requestIdPattern.test(receipt.requestId) ||
        typeof receipt.receiptToken !== 'string' || !receiptPattern.test(receipt.receiptToken)) return null
    return receipt as Receipt
  } catch { return null }
}

function createReceipt(owner: string): Receipt {
  const bytes = crypto.getRandomValues(new Uint8Array(32))
  const receiptToken = [...bytes].map(value => value.toString(16).padStart(2, '0')).join('')
  return { owner, requestId: crypto.randomUUID(), receiptToken, endpoint: approvedProdUrl }
}

async function sendReceiptAction(receipt: Receipt, action: 'request' | 'run', password?: string) {
  if (!publishableKey) throw new Error('service_unavailable')
  const sessionResult = await supabase!.auth.getSession()
  const session = sessionResult.data.session
  if (session && session.user.id !== receipt.owner) throw new Error('owner_changed')
  if (action === 'request' && (!session || session.user.id !== receipt.owner || !session.access_token)) {
    throw new Error('owner_changed')
  }
  const response = await fetch(`${approvedProdUrl}/functions/v1/delete-account`, {
    method: 'POST',
    cache: 'no-store',
    headers: {
      apikey: publishableKey,
      'content-type': 'application/json',
      ...(action === 'request' && session ? { authorization: `Bearer ${session.access_token}` } : {}),
    },
    body: JSON.stringify(action === 'request'
      ? { action, requestId: receipt.requestId, receiptToken: receipt.receiptToken,
          expectedOwner: receipt.owner, confirm: 'DELETE_MY_ACCOUNT', password }
      : { action, requestId: receipt.requestId, receiptToken: receipt.receiptToken }),
  })
  let body: { state?: string; error?: string } = {}
  try { body = await response.json() as typeof body } catch { /* handled as generic failure */ }
  return { status: response.status, body }
}

export function DeletionRequest({ session }: { session: Session | null }) {
  const [receipt, setReceipt] = useState<Receipt | null>(() => loadReceipt())
  const [password, setPassword] = useState('')
  const [confirmed, setConfirmed] = useState(false)
  const [state, setState] = useState<DeletionState>(() => receipt ? 'pending' : 'idle')
  const [message, setMessage] = useState('')

  useEffect(() => {
    if (receipt && session && receipt.owner !== session.user.id) {
      setMessage('Bu sekmede başka bir hesap açık. Çıkış yaptıktan sonra doğru hesapla devam et.')
    }
  }, [receipt, session])

  async function advance(saved: Receipt, includeRequest: boolean, currentPassword?: string) {
    setState('submitting'); setMessage('')
    try {
      let first = await sendReceiptAction(saved, 'run')
      // An unused receipt is rejected by run. Re-authenticate and create the
      // deletion fence only after that exact receipt is safely stored.
      if (first.status === 403 && includeRequest) {
        const requested = await sendReceiptAction(saved, 'request', currentPassword)
        if (requested.status !== 202) throw new Error(requested.body.error === 'reauthentication_failed' ? 'reauthentication_failed' : 'request_rejected')
        first = await sendReceiptAction(saved, 'run')
      }
      for (let attempt = 0; attempt < 8; attempt++) {
        const result = attempt === 0 ? first : await sendReceiptAction(saved, 'run')
        if ((result.status === 200 || result.status === 202) && result.body.state === 'completed') {
          if (session?.user.id === saved.owner) await supabase!.auth.signOut({ scope: 'local' })
          sessionStorage.removeItem(receiptKey); setReceipt(null); setState('completed')
          setMessage('Silme işlemi sunucu tarafından tamamlandı. Bu cihazdaki yerel sürüş arşivi ayrıca cihazda kalır.')
          return
        }
        if (result.body.state === 'blocked_planet') { setState('blocked'); setMessage('Ortak Planet kaydı insan incelemesi gerektiriyor; silme tamamlandı sayılmaz.'); return }
        if (result.body.state !== 'pending' && result.body.state !== 'purged' && result.body.state !== 'busy') {
          throw new Error('resume_unavailable')
        }
        if (result.body.state === 'busy') break
      }
      setState('pending'); setMessage('Talep güvenli şekilde alındı, işlem henüz tamamlanmadı. Aynı sekmede daha sonra devam edebilirsin.')
    } catch (error) {
      setState('failed')
      const code = error instanceof Error ? error.message : 'request_failed'
      setMessage(code === 'reauthentication_failed'
        ? 'Parola doğrulanamadı. Hesabın ve verilerin korunuyor.'
        : code === 'owner_changed'
          ? 'Hesap değişti. Talep gönderilmedi; doğru hesapla yeniden giriş yap.'
          : 'Talep doğrulanamadı veya hizmet şu anda kullanılamıyor. Silme tamamlanmadı; aynı sekmede güvenle tekrar deneyebilirsin.')
    } finally { setPassword(''); setState(current => current === 'submitting' ? 'pending' : current) }
  }

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (!deletionEnabled || !supabase || !session || !confirmed || !password) return
    let saved = receipt
    if (saved && saved.owner !== session.user.id) { setMessage('Önce doğru hesapla giriş yap.'); return }
    if (!saved) {
      saved = createReceipt(session.user.id)
      // Persist the one-purpose recovery capability before the destructive request.
      sessionStorage.setItem(receiptKey, JSON.stringify(saved))
      setReceipt(saved)
    }
    await advance(saved, true, password)
  }

  const canResume = !!receipt && (!session || session.user.id === receipt.owner)
  return <section className="deletion-card" aria-labelledby="delete-title">
    <h2 id="delete-title">Hesap ve ilişkili verileri sil</h2>
    {!deletionEnabled && <p className="notice">Otomatik parola doğrulamalı web silme formu etkin değil. Yukarıdaki destek e-postası varsa dış silme başvurusunu o kanaldan iletebilirsin.</p>}
    {deletionEnabled && !session && <p>Devam etmek için DriveIt hesabına giriş yap. Oturum açma, hesap sahibini doğrulamak için gereklidir.</p>}
    {deletionEnabled && session && state !== 'completed' && <form onSubmit={submit}>
      <label>Mevcut hesap şifresi<input type="password" autoComplete="current-password" required value={password} onChange={event => setPassword(event.target.value)} /></label>
      <label className="confirm-delete"><input type="checkbox" checked={confirmed} onChange={event => setConfirmed(event.target.checked)} />DriveIt hesabımın ve sunucudaki ilişkili kişisel verilerin silinmesini istiyorum.</label>
      <button className="button danger" disabled={state === 'submitting' || !confirmed || !password}>{state === 'submitting' ? 'Güvenli işlem yürütülüyor…' : 'Hesap silme talebini gönder'}</button>
    </form>}
    {canResume && (state === 'pending' || state === 'failed') && <button className="button secondary" onClick={() => void advance(receipt!, false)}>Aynı talebe güvenle devam et</button>}
    {message && <p role="status" className="notice">{message}</p>}
    {state === 'blocked' && <p>Hesap erişimi güvenli biçimde kısıtlı kalır; inceleme için support@driveit.com.tr adresine hassas bilgi eklemeden başvurabilirsin. Silme tamamlanmış sayılmaz.</p>}
  </section>
}
