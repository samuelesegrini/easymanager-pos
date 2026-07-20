# easymanager

Gestionale iOS (iPhone/iPad) per un singolo ristorante. Spec: `docs/superpowers/specs/2026-07-19-easymanager-design.md`.

## Setup
1. `brew install xcodegen` + Xcode 16+ + Docker. Per la Supabase CLI, `brew install supabase/tap/supabase` di solito basta, ma su alcune macchine il binario del tap non parte (firma non valida) e `brew reinstall` richiede Command Line Tools più recenti: se capita, installa la CLI con un altro metodo (vedi [release GitHub](https://github.com/supabase/cli/releases)). In ogni caso `supabase --version` deve funzionare prima di `supabase start`.
2. `xcodegen generate` → apri `EasyManager.xcodeproj`
3. `supabase start` (backend locale), credenziali: vedi `Packages/EMCore/Sources/EMCore/SupabaseConfig.swift`

## Struttura
- `App/` — target applicazione (composizione, zero logica)
- `Packages/` — Swift Package locali (EMCore, EMDesignSystem, feature…)
- `supabase/` — migrazioni, seed, config del backend
- `scripts/verify.sh` — build + tutti i test
