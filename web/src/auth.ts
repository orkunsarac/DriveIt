import { createClient } from '@supabase/supabase-js'
import legalBundle from '../../assets/legal/legal_documents.json'

const approvedRef = import.meta.env.VITE_APPROVED_PROD_PROJECT_REF as string | undefined
const verifiedProdRef = 'arwnbogcswisfesayosy'
const targetBound = approvedRef === verifiedProdRef
const PROD_URL = targetBound ? `https://${approvedRef}.supabase.co` : ''
const url = import.meta.env.VITE_SUPABASE_URL as string | undefined
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined
function publicKey(value: string): boolean {
  if (value.startsWith('sb_publishable_')) return true
  try { const part = value.split('.')[1]; const payload = JSON.parse(atob(part.replace(/-/g, '+').replace(/_/g, '/'))); return payload.role === 'anon' && payload.ref === approvedRef } catch { return false }
}
export const supabase = targetBound && import.meta.env.VITE_AUTH_ENABLED === 'true' && url === PROD_URL && !!key && publicKey(key) ? createClient(PROD_URL, key, { auth: { flowType: 'pkce', detectSessionInUrl: true } }) : null
export function pinnedClient(token: string) {
  if (!supabase || !key) throw new Error('Auth unavailable')
  return createClient(PROD_URL, key, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false }, global: { headers: { Authorization: `Bearer ${token}` } } })
}
function validRedirect(value: string): boolean {
  try { const u = new URL(value); return u.protocol === 'https:' && u.origin === window.location.origin && u.pathname === '/sifre-sifirlama' && !u.search && !u.hash && !u.username && !u.password } catch { return false }
}
export const resetRedirect = import.meta.env.VITE_AUTH_REDIRECT_URL as string | undefined
export const resetEnabled = !!supabase && import.meta.env.VITE_PASSWORD_RESET_ENABLED === 'true' && !!resetRedirect && validRedirect(resetRedirect)
export const deletionEnabled = !!supabase && import.meta.env.VITE_ACCOUNT_DELETION_ENABLED === 'true'
const deletionEmailCandidate = (import.meta.env.VITE_ACCOUNT_DELETION_EMAIL as string | undefined)?.trim() || legalBundle.support_email
export const deletionSupportEmail = deletionEmailCandidate && /^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(deletionEmailCandidate) && !/[\r\n]/.test(deletionEmailCandidate)
  ? deletionEmailCandidate
  : undefined
export const deletionSupportHref = deletionSupportEmail
  ? `mailto:${deletionSupportEmail}?subject=${encodeURIComponent('DriveIt hesap silme talebi')}`
  : undefined
export const approvedProdUrl = PROD_URL
export const publishableKey = key
