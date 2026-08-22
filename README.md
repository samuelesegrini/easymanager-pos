# easymanager

Gestionale iOS (iPhone/iPad) per un singolo ristorante. Spec: `docs/superpowers/specs/2026-07-19-easymanager-design.md`.

## Setup
1. `brew install xcodegen` + Xcode 27+ + Docker. Per la Supabase CLI, `brew install supabase/tap/supabase` di solito basta, ma su alcune macchine il binario del tap non parte (firma non valida) e `brew reinstall` richiede Command Line Tools più recenti: se capita, installa la CLI con un altro metodo (vedi [release GitHub](https://github.com/supabase/cli/releases)). In ogni caso `supabase --version` deve funzionare prima di `supabase start`.
2. `xcodegen generate` → apri `EasyManager.xcodeproj`
3. `supabase start` (backend locale). L'host risolve `EM_SUPABASE_URL` e
   `EM_SUPABASE_ANON_KEY` in `App/Application/EMCoreHostConfiguration.swift` e
   passa valori espliciti a EMCore.

## Struttura
- `App/` — target applicazione (composizione, zero logica)
- `Packages/` — Swift Package locali (EMCore, EMDesignSystem, feature…)
- `supabase/` — migrazioni, seed, config del backend
- `scripts/verify.sh` — build + tutti i test
- `scripts/docs.sh` — genera la documentazione DocC dei pacchetti

EMCore è un package Swift 6.3 indipendente con baseline iOS/macOS 27. La sua
interfaccia pubblica non espone Supabase; per composizione, errori tipizzati,
concorrenza e backend alternativi vedi `Packages/EMCore/README.md`.

## Documentazione
Ogni pacchetto è documentato con [DocC](https://www.swift.org/documentation/docc/):
commenti simbolo sull'API pubblica e un catalogo `.docc` con pagina di apertura e
argomenti. Il quadro d'insieme dell'architettura è l'articolo *Architettura* nel
catalogo di EMCore.

- In Xcode: **Product ▸ Build Documentation** (⌃⌥⌘D), poi sfoglia nel Documentation Viewer.
- Da riga di comando: `scripts/docs.sh` genera un `.doccarchive` per pacchetto sotto `DerivedData/`.
