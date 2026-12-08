// Local-only preflight. No Supabase writes, DATA/MAIL commands or secret persistence.
import tls from 'node:tls'
import { readFile } from 'node:fs/promises'
import { pathToFileURL } from 'node:url'
import { createRequire } from 'node:module'
import { open } from 'node:fs/promises'

export const callback = 'com.osaracx.driveit://auth/callback'
export async function loadProposal() {
  const plan = JSON.parse(await readFile(new URL('../supabase/prod/p2_auth_email_proposal.json', import.meta.url)))
  const templates = await Promise.all(['confirmation', 'recovery'].map(name => readFile(new URL(`../supabase/prod/email-templates/${name}.html`, import.meta.url), 'utf8')))
  return { plan, templates }
}
export function validate({ plan, templates }) {
  const reject = code => { throw new Error(code) }
  if (plan.projectRef !== 'arwnbogcswisfesayosy') reject('wrong_project')
  const expected = { host: 'smtp.resend.com', port: 465, tlsMode: 'implicit-tls', username: 'resend', senderEmail: 'noreply@driveit.com.tr', senderName: 'DriveIt', requiredKeyPermission: 'sending_access', requiredKeyDomain: 'driveit.com.tr' }
  if (Object.entries(expected).some(([k,v]) => plan.smtp[k] !== v)) reject('unsafe_smtp')
  const auth = plan.auth
  if (auth.siteUrl !== 'https://driveit.com.tr' || JSON.stringify(auth.redirectAllowlist) !== JSON.stringify([callback])) reject('unsafe_redirect')
  if (auth.disableSignup !== true || auth.emailConfirmationRequired !== true) reject('unsafe_signup')
  for (const key of ['automaticSdkRefresh', 'automaticSdkCallback', 'groupDriveEnabled', 'playAuthEnabled', 'playSyncEnabled', 'workerSchedulingEnabled']) if (auth[key] !== false) reject('activation_not_approved')
  for (const text of templates) {
    const guard = `{{ if eq .RedirectTo "${callback}" }}`
    const link = '<a href="{{ .ConfirmationURL }}">'
    const positions = [guard, link, '{{ else }}', '{{ end }}'].map(s => text.indexOf(s))
    if (positions.some(p => p < 0) || positions.some((p,i) => i && p <= positions[i-1])) reject('unsafe_template')
    if ((text.match(/href=/g) || []).length !== 1 || /\.SiteURL|\.TokenHash/.test(text)) reject('unsafe_template_link')
  }
}

export function smtpProbe({ key, connect = tls.connect, timeout = 20000 } = {}) {
  if (key !== undefined && !/^re_[A-Za-z0-9_-]+$/.test(key)) return Promise.reject(new Error('invalid_key_format'))
  return new Promise((resolve, reject) => {
    let state = 'greeting', pending = '', settled = false
    const socket = connect({ host: 'smtp.resend.com', port: 465, servername: 'smtp.resend.com', rejectUnauthorized: true, minVersion: 'TLSv1.2' })
    const finish = error => {
      if (settled) return
      settled = true
      clearTimeout(timer)
      key = undefined
      socket.destroy()
      error ? reject(error) : resolve()
    }
    const timer = setTimeout(() => finish(new Error('smtp_timeout')), timeout)
    socket.on('error', error => {
      const code = ['ENOTFOUND', 'EAI_AGAIN', 'ECONNREFUSED', 'ETIMEDOUT', 'CERT_HAS_EXPIRED', 'ERR_TLS_CERT_ALTNAME_INVALID', 'UNABLE_TO_VERIFY_LEAF_SIGNATURE'].includes(error.code) ? error.code : 'UNKNOWN'
      finish(new Error(`smtp_transport_${code}`))
    })
    socket.on('close', () => { if (!settled) finish(new Error('smtp_closed_early')) })
    socket.on('data', chunk => {
      pending += chunk.toString('utf8')
      if (pending.length > 65536) { finish(new Error('smtp_reply_too_large')); return }
      let boundary
      while ((boundary = pending.indexOf('\r\n')) >= 0 && !settled) {
        const line = pending.slice(0, boundary); pending = pending.slice(boundary + 2)
        if (/^\d{3}-/.test(line)) continue
        if (!/^\d{3} /.test(line)) { finish(new Error('smtp_invalid_reply')); return }
        const code = Number(line.slice(0, 3))
        if (state === 'greeting' && code === 220) {
          state = 'ehlo'; socket.write('EHLO driveit.com.tr\r\n')
        } else if (state === 'ehlo' && code === 250) {
          if (key) {
            state = 'auth'
            socket.write(`AUTH PLAIN ${Buffer.from(`\0resend\0${key}`).toString('base64')}\r\n`)
            key = undefined
          } else { state = 'quit'; socket.write('QUIT\r\n') }
        } else if (state === 'auth' && code === 235) {
          state = 'quit'; socket.write('QUIT\r\n')
        } else if (state === 'quit' && code === 221) { finish() }
        else { finish(new Error('smtp_protocol_or_auth_rejected')) }
      }
    })
  })
}

export async function recoveryOnce({ key, email, arm, fetchImpl = globalThis.fetch }) {
  const memory = new Map()
  let client
  const result = { status: 'FAIL', stage: 'input_validation', requestState: 'NOT_ATTEMPTED', recoveryHttp: null, recoveryAccepted: false, outboundRequests: 0, pkce: false, smtpAuthentication: 'UNVERIFIED', resendStatus: 'UNVERIFIED', recipientInbox: 'UNVERIFIED', emailDeliveryPassed: false, startedUtc: new Date().toISOString(), nextAction: 'STOP_NO_RESEND' }
  const fail = code => { result.localError = code; throw new Error(code) }
  try {
    key = typeof key === 'string' ? key.trim() : ''
    email = typeof email === 'string' ? email.trim() : ''
    if (/^(sbp_|re_|sb_secret_|eyJ)/.test(key)) fail('wrong_recovery_key_type')
    if (!/^sb_publishable_[A-Za-z0-9_-]+$/.test(key)) fail('invalid_recovery_publishable_key')
    if (!/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(email)) fail('invalid_recovery_email')
    result.stage = 'sdk_load'
    let createClient
    try { ({ createClient } = createRequire(new URL('../web/package.json', import.meta.url))('@supabase/supabase-js')) }
    catch { fail('recovery_sdk_load_failed') }
    const guardedFetch = async (url, options) => {
      result.stage = 'request_guard'
      let target, body
      try { target = new URL(url); body = JSON.parse(options.body) } catch { fail('single_recovery_request_guard') }
      if (target.origin !== 'https://arwnbogcswisfesayosy.supabase.co' || target.pathname !== '/auth/v1/recover' || options.method !== 'POST' || target.searchParams.size !== 1 || target.searchParams.get('redirect_to') !== callback || body.email !== email || body.code_challenge_method !== 's256' || !/^[A-Za-z0-9_-]{43}$/.test(body.code_challenge) || body.code_verifier || result.outboundRequests !== 0) fail('single_recovery_request_guard')
      result.stage = 'attempt_marker'
      try { await arm() } catch (error) { fail(error?.code === 'EEXIST' ? 'recovery_attempt_already_exists' : 'recovery_attempt_marker_failed') }
      result.outboundRequests++
      result.pkce = true
      result.requestState = 'ATTEMPTED_OUTCOME_UNKNOWN'
      result.stage = 'http_recovery'
      let response
      try { response = await fetchImpl(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(25000) }) }
      catch { fail('single_recovery_transport_failed_no_retry') }
      result.recoveryHttp = response.status
      result.requestState = 'HTTP_RESPONSE_RECEIVED'
      result.stage = 'http_response'
      const requestId = response.headers.get('x-request-id') || response.headers.get('sb-request-id')
      if (requestId && /^[a-f0-9-]{32,36}$/i.test(requestId)) result.requestId = requestId
      if (!response.ok) {
        const raw = await response.clone().text()
        try { const error = JSON.parse(raw); if (typeof error.code === 'string' && /^[a-z0-9_]{1,80}$/.test(error.code)) result.authErrorCode = error.code } catch {}
        if (/\b535\b/.test(raw)) result.smtpAuthentication = 'FAIL_535'
      }
      return response
    }
    client = createClient('https://arwnbogcswisfesayosy.supabase.co', key, {
      global: { fetch: guardedFetch },
      auth: { flowType: 'pkce', persistSession: false, autoRefreshToken: false, detectSessionInUrl: false,
        experimental: { appendPkceFlowIdToRedirects: false },
        storage: { getItem: name => memory.get(name) ?? null, setItem: (name, value) => { memory.set(name, value) }, removeItem: name => { memory.delete(name) } },
      },
    })
    result.stage = 'sdk_recovery'
    const { error } = await client.auth.resetPasswordForEmail(email, { redirectTo: callback })
    result.recoveryAccepted = !error && result.recoveryHttp === 200
    if (result.recoveryAccepted) { result.status = 'PARTIAL'; result.stage = 'complete' }
    else if (!result.localError && !result.authErrorCode) result.localError = 'sdk_recovery_rejected'
  } catch { if (!result.localError) result.localError = 'recovery_sdk_local_failure' }
  finally {
    memory.clear(); key = null; email = null
    if (client) { try { await client.auth.stopAutoRefresh() } catch {} }
    result.finishedUtc = new Date().toISOString()
  }
  return result
}

async function recoveryMain(localTest = false) {
  let result
  try {
    const chunks = []
    for await (const chunk of process.stdin) { chunks.push(chunk); if (chunks.reduce((n,c) => n+c.length, 0) > 8192) throw new Error('input_too_large') }
    let input
    try { input = JSON.parse(Buffer.concat(chunks).toString('utf8').replace(/^\uFEFF/, '')) }
    catch { throw new Error('invalid_recovery_input_json') }
    const marker = new URL('../tmp/p2-recovery-single-attempt.json', import.meta.url)
    result = await recoveryOnce({ key: input.key, email: input.email,
      arm: localTest ? async () => {} : async () => {
        const file = await open(marker, 'wx')
        try { await file.writeFile(JSON.stringify({ project: 'arwnbogcswisfesayosy', action: 'one-pkce-recovery-request', startedUtc: new Date().toISOString(), retryAllowed: false })); await file.sync() } finally { await file.close() }
      },
      ...(localTest ? { fetchImpl: async () => new Response('{}', { status: 200 }) } : {}),
    })
    input.key = null; input.email = null
  } catch (error) {
    const code = ['input_too_large','invalid_recovery_input_json'].includes(error?.message) ? error.message : 'recovery_cli_local_failure'
    result = { status: 'FAIL', stage: 'stdin_json', requestState: 'NOT_ATTEMPTED', outboundRequests: 0, recoveryAccepted: false, emailDeliveryPassed: false, localError: code, nextAction: 'STOP_NO_RESEND' }
  }
  if (localTest) result.mode = 'LOCAL_MOCK_TRANSPORT_ONLY'
  console.log(JSON.stringify(result))
  if (result.status === 'FAIL') process.exitCode = 1
}

async function main() {
  try {
    const args = process.argv.slice(2)
    if (args.length === 1 && args[0] === '--recovery-once-stdin') { await recoveryMain(); return }
    if (args.length === 1 && args[0] === '--recovery-local-test-stdin') { await recoveryMain(true); return }
    if (args.some(arg => !['--tls', '--authenticate-stdin'].includes(arg))) throw new Error('unknown_option')
    validate(await loadProposal())
    console.log('PASS: offline proposal and template safety checks')
    if (args.length) {
      let key
      if (args.includes('--authenticate-stdin')) {
        // Intended only for the hidden-input PowerShell wrapper; never CLI arguments.
        const chunks = []
        for await (const chunk of process.stdin) {
          chunks.push(chunk)
          if (chunks.reduce((n,c) => n+c.length, 0) > 4096) throw new Error('input_too_large')
        }
        key = Buffer.concat(chunks).toString('utf8').trim()
      }
      try { await smtpProbe({ key }) } finally { key = undefined }
      console.log('PASS: SMTP TLS/EHLO' + (args.includes('--authenticate-stdin') ? '/AUTH' : '') + '; no email sent')
    }
    console.log('NOT RUN: live Supabase settings, delivery and Android live PKCE acceptance')
  } catch (error) {
    const code = /^(smtp_[A-Za-z0-9_]+|wrong_project|unsafe_[a-z_]+|activation_not_approved|unknown_option|input_too_large|invalid_key_format)$/.test(error.message) ? error.message : 'preflight_failed'
    console.error(`FAIL: ${code}; server replies and credentials suppressed`)
    process.exitCode = 1
  }
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main()
