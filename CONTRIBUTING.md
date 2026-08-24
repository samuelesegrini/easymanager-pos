# Contributing

Thanks for helping improve EasyManagerKit.

## Before opening a change

1. Start from an issue or a short design note for public API or dependency-graph
   changes.
2. Keep feature engines backend-neutral and UI-free. Put SwiftUI in `*UI`, real
   device translation in adapter products, and deterministic doubles in
   `*Testing`.
3. Prefer feature-owned vocabulary over a new shared domain module. Add a value
   to `EMEssentials` only when it is genuinely technical and used across
   unrelated features.
4. Add behavior tests through public seams. Do not make tests depend on the
   private app or Supabase implementation.

## Local checks

Run focused tests while developing, then run the release gate before requesting
review:

```sh
./scripts/verify.sh
```

The release gate checks the architecture, all root tests and traits, a release
build, public consumer fixtures, UI policy, and DocC. Private backend harnesses
are opt-in with `EM_IT=1`.

Release verification also scans the complete Git history for credentials with
[Gitleaks](https://github.com/gitleaks/gitleaks). Install it with
`brew install gitleaks` before running the gate locally. Reviewed deterministic
fixtures are documented by exact fingerprint in `.gitleaksignore`; never add a
broad path or rule exclusion.

Use imperative commit subjects and call out intentional source-breaking changes
with `!` when appropriate. Do not include credentials, customer data, or real
partner payloads in tests.

By participating, you agree to follow [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).
