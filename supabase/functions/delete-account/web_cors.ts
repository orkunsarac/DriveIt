export type WebCorsDecision = { allowed: boolean; headers: Headers }

/** Optional browser access is restricted to one explicitly configured HTTPS origin.
 * Native requests without Origin keep working and receive no CORS permission.
 */
export function accountDeletionCors(request: Request, configuredOrigin: string | undefined): WebCorsDecision {
  const headers = new Headers({ vary: 'Origin' })
  const origin = request.headers.get('origin')
  if (origin === null) return { allowed: true, headers: new Headers() }
  let exact = false
  try {
    const parsed = new URL(configuredOrigin ?? '')
    exact = parsed.protocol === 'https:' && parsed.origin === configuredOrigin &&
      parsed.username === '' && parsed.password === '' &&
      parsed.pathname === '/' && parsed.search === '' && parsed.hash === '' && origin === configuredOrigin
  } catch { /* Missing or malformed setup fails closed for browsers. */ }
  if (!exact) return { allowed: false, headers }
  headers.set('access-control-allow-origin', origin)
  headers.set('access-control-allow-methods', 'POST, OPTIONS')
  headers.set('access-control-allow-headers', 'authorization, apikey, content-type, x-client-info')
  headers.set('access-control-max-age', '600')
  return { allowed: true, headers }
}

export function withAccountDeletionCors(request: Request, response: Response, configuredOrigin: string | undefined): Response {
  const decision = accountDeletionCors(request, configuredOrigin)
  const headers = new Headers(response.headers)
  decision.headers.forEach((value, key) => headers.set(key, value))
  return new Response(response.body, { status: response.status, statusText: response.statusText, headers })
}
