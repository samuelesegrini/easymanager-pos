# easymanager

Gestionale iOS (iPhone/iPad) per un singolo ristorante. Spec: `docs/superpowers/specs/2026-07-19-easymanager-design.md`.

## Setup
1. `brew install xcodegen supabase/tap/supabase` + Xcode 16+ + Docker
2. `xcodegen generate` → apri `EasyManager.xcodeproj`
3. `supabase start` (backend locale), credenziali: vedi `App/SupabaseConfig.swift`

## Struttura
- `App/` — target applicazione (composizione, zero logica)
- `Packages/` — Swift Package locali (EMCore, EMDesignSystem, feature…)
- `supabase/` — migrazioni, seed, config del backend
- `scripts/verify.sh` — build + tutti i test
