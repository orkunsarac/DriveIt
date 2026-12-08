import test from 'node:test'
import assert from 'node:assert/strict'
import { EventEmitter } from 'node:events'
import { loadProposal, validate, smtpProbe } from './p2_smtp_preflight.mjs'
import { recoveryOnce } from './p2_smtp_preflight.mjs'
import { spawnSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

test('proposal and templates are safe without activation', async () => validate(await loadProposal()))
test('wrong project, wildcard, unsafe TLS and activation are rejected', async () => {
  const original = await loadProposal()
  const changes = [['projectRef','viqngnjfgknpxtoapzcg'],['auth.siteUrl','http://localhost'],['auth.redirectAllowlist',['com.osaracx.driveit://**']],['auth.disableSignup',false],['auth.groupDriveEnabled',true],['auth.playAuthEnabled',true],['auth.playSyncEnabled',true],['auth.automaticSdkRefresh',true],['smtp.port',587],['smtp.requiredKeyPermission','full_access']]
  for (const [path, value] of changes) {
    const proposal = structuredClone(original)
    const parts = path.split('.'), key = parts.pop()
    const parent = parts.reduce((node,part) => node[part], proposal.plan)
    parent[key] = value
    assert.throws(() => validate(proposal), undefined, path)
  }
})
test('template cannot skip verification or allow fallback to presentation site', async () => {
  const proposal = await loadProposal()
  for (const replacement of ['{{ .RedirectTo }}', '{{ .SiteURL }}']) {
    assert.throws(() => validate({ ...proposal, templates: [proposal.templates[0].replace('{{ .ConfirmationURL }}', replacement)] }))
  }
  assert.throws(() => validate({ ...proposal, templates: [proposal.templates[0].replace('{{ if eq', '{{ if ne')] }))
})
test('SMTP preflight validates TLS and never sends mail', async () => {
  for (const key of [undefined, 're_synthetic']) {
    const commands = []
    const connect = options => {
      assert.equal(options.rejectUnauthorized, true)
      assert.equal(options.servername, 'smtp.resend.com')
      assert.equal(options.port, 465)
      const socket = new EventEmitter()
      socket.destroy = () => {}
      socket.write = command => {
        commands.push(command.split(' ')[0].trim())
        const response = command.startsWith('EHLO') ? '250-AUTH PLAIN\r\n250 OK\r\n' : command.startsWith('AUTH') ? '235 OK\r\n' : '221 Bye\r\n'
        queueMicrotask(() => socket.emit('data', Buffer.from(response)))
      }
      queueMicrotask(() => socket.emit('data', Buffer.from('220 Ready\r\n')))
      return socket
    }
    await smtpProbe({ key, connect })
    assert.deepEqual(commands, key ? ['EHLO','AUTH','QUIT'] : ['EHLO','QUIT'])
  }
})
test('SMTP bad reply, disconnect and timeout fail closed', async () => {
  for (const behavior of ['reject','disconnect','timeout']) {
    const connect = () => {
      const socket = new EventEmitter()
      socket.destroy = () => {}
      socket.write = () => {}
      if (behavior !== 'timeout') queueMicrotask(() => behavior === 'reject' ? socket.emit('data', Buffer.from('550 No\r\n')) : socket.emit('close'))
      return socket
    }
    await assert.rejects(smtpProbe({ connect, timeout: 20 }))
  }
})

test('real installed SDK sends one PKCE recovery request with the exact Android redirect', async () => {
  let calls = 0, arms = 0
  const result = await recoveryOnce({ key: 'sb_publishable_synthetic', email: 'synthetic@example.invalid', arm: async () => { arms++ }, fetchImpl: async (url, options) => {
    calls++
    assert.equal(new URL(url).searchParams.get('redirect_to'), 'com.osaracx.driveit://auth/callback')
    assert.equal(JSON.parse(options.body).code_challenge_method, 's256')
    assert.equal(options.redirect, 'error')
    return new Response('{}', { status: 200 })
  } })
  assert.equal(calls, 1); assert.equal(arms, 1); assert.equal(result.pkce, true)
  assert.equal(result.recoveryAccepted, true); assert.equal(result.status, 'PARTIAL')
  assert.equal(result.emailDeliveryPassed, false)
  assert.doesNotMatch(JSON.stringify(result), /sb_publishable_|synthetic@example|code_challenge|verifier|redirect_to/)
})

test('recovery server error and used attempt marker do not cause retries', async () => {
  let calls = 0
  const result = await recoveryOnce({ key: 'sb_publishable_synthetic', email: 'synthetic@example.invalid', arm: async () => {}, fetchImpl: async () => {
    calls++; return new Response(JSON.stringify({ code: 'unexpected_failure', msg: '535 synthetic secret and link must not be logged' }), { status: 500 })
  } })
  assert.equal(calls, 1); assert.equal(result.status, 'FAIL'); assert.equal(result.smtpAuthentication, 'FAIL_535')
  assert.equal(result.authErrorCode, 'unexpected_failure')
  assert.doesNotMatch(JSON.stringify(result), /secret and link|synthetic@example|sb_publishable_/)
  const blocked = await recoveryOnce({ key: 'sb_publishable_synthetic', email: 'synthetic@example.invalid', arm: async () => { throw new Error('attempt already exists') }, fetchImpl: async () => { calls++; return new Response('{}') } })
  assert.equal(calls, 1); assert.equal(blocked.recoveryAccepted, false)
  assert.equal(blocked.requestState, 'NOT_ATTEMPTED')
})

test('wrong credential type and invalid email produce a structured pre-send failure', async () => {
  let arms = 0, calls = 0
  for (const key of ['sbp_synthetic', 're_synthetic', 'sb_secret_synthetic', 'eyJsynthetic']) {
    const result = await recoveryOnce({ key, email: 'synthetic@example.invalid', arm: async () => { arms++ }, fetchImpl: async () => { calls++; return new Response('{}') } })
    assert.equal(result.localError, 'wrong_recovery_key_type')
    assert.equal(result.requestState, 'NOT_ATTEMPTED')
    assert.equal(result.stage, 'input_validation')
    assert.doesNotMatch(JSON.stringify(result), /sbp_synthetic|re_synthetic|sb_secret_|eyJsynthetic|synthetic@example/)
  }
  const badEmail = await recoveryOnce({ key: 'sb_publishable_synthetic', email: 'invalid', arm: async () => { arms++ } })
  assert.equal(badEmail.localError, 'invalid_recovery_email')
  assert.equal(arms, 0); assert.equal(calls, 0)
})

test('transport failure remains uncertain and never retries', async () => {
  let calls = 0
  const result = await recoveryOnce({ key: 'sb_publishable_synthetic', email: 'synthetic@example.invalid', arm: async () => {}, fetchImpl: async () => { calls++; throw new Error('sensitive transport details must not escape') } })
  assert.equal(calls, 1)
  assert.equal(result.requestState, 'ATTEMPTED_OUTCOME_UNKNOWN')
  assert.equal(result.localError, 'single_recovery_transport_failed_no_retry')
  assert.equal(result.recoveryHttp, null)
  assert.doesNotMatch(JSON.stringify(result), /sensitive transport details/)
})

test('CLI invalid JSON returns safe structured output instead of discarded stderr', () => {
  const child = spawnSync(process.execPath, [fileURLToPath(new URL('./p2_smtp_preflight.mjs', import.meta.url)), '--recovery-local-test-stdin'], { input: '{invalid', encoding: 'utf8' })
  assert.equal(child.status, 1)
  const result = JSON.parse(child.stdout)
  assert.equal(result.localError, 'invalid_recovery_input_json')
  assert.equal(result.requestState, 'NOT_ATTEMPTED')
  assert.equal(result.outboundRequests, 0)
})
