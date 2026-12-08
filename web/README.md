# DriveIt web

## Current public presentation build

Cloudflare project: `driveit-web`, Direct Upload, temporary URL
`https://driveit-web.pages.dev`. Intended future domain: `driveit.com.tr`;
this preparation makes no DNS or hosting changes.

Run from the repository root:

```powershell
npm --prefix web test
npm --prefix web run build
node --test web/checks/public-build.test.mjs
Compress-Archive -Path web/dist/* -DestinationPath web/driveit-web-direct-upload.zip -Force
```

Upload `web/driveit-web-direct-upload.zip` or the contents of `web/dist` in
Cloudflare Direct Upload. `index.html`, `_headers`, `_redirects`, images and
`assets/` must be at the upload root, not inside another `dist/` folder.
Never upload the repository, `web/`, `.env` files or `node_modules`.

The default build uses `PromoApp.tsx` and contains only the introduction.
It includes no Supabase SDK, account forms, legal draft routes, external
support/deletion link, analytics or backend connection. Its emitted CSP
sets `connect-src 'none'` and `form-action 'none'`.
Existing portal and legal sources are retained. The explicit Vite mode
`portal` selects the old portal entry and headers for future local work;
that output is not approved for publication. Environment flags alone cannot
activate the portal in the default presentation build.

The instructions below concern that retained, inactive portal only.

Run `npm install`, then `npm run dev`, `npm test`, or `npm run build` in this directory. `public/_redirects` provides SPA history fallback and `public/_headers` provides browser security headers for Cloudflare Pages. No deployment is configured.

Copy `.env.example` to `.env.local`; all `VITE_` values are public and embedded into build output. Never use a secret or service-role key. Auth and external deletion default off and accept only the exact verified PROD project URL plus a publishable key. Verify the publishable key in the PROD Dashboard; its format alone cannot establish project ownership. Password recovery is separately gated and requires an exact same-origin HTTPS `/sifre-sifirlama` URL added to the Supabase allowlist. Android Auth remains on its independent `com.osaracx.driveit://auth/callback` allowlist entry and must not be replaced by the website URL. The hosted deletion Function requires a separately configured exact HTTPS `ACCOUNT_DELETION_WEB_ORIGIN` to allow the web origin; missing/mismatched origin fails closed. Its browser `request` path still verifies the bearer JWT, exact Auth UID, current password, explicit delete phrase and hashed receipt. The receipt is held in the current tab's session storage, not URL/logs/local storage; do not advertise the path as operational until interrupted-flow recovery is separately accepted. Signup stays closed on the server; legal pages stay marked draft and no website is published by this repository.

Selected host: Cloudflare Pages Direct Upload on the Free plan. The existing `driveit-web` project receives only the reviewed presentation artifact described above. Publication and custom-domain setup are performed separately by the owner.

No production Auth settings, Function deployment, email, or web publication is performed here. Live account operations require separate approval and isolated acceptance; do not test against production accounts.
