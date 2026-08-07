// I tipi di Supabase (SupabaseClient in testa) compaiono nelle firme pubbliche
// di EMCore — repository, PinService, RealtimeObserver — quindi chi importa
// EMCore deve poterli nominare senza dichiarare a sua volta la dipendenza.
// È lo stesso schema che supabase-swift usa al proprio interno (Sources/*/Exports.swift).
@_exported import Supabase

// `RPCParams` e `#rpcParams` vivono in EMMacros — una macro deve dichiarare il
// tipo che produce, e non può nominare un tipo del pacchetto che la importa.
// Riesportarli tiene la cosa invisibile a chi usa EMCore.
@_exported import EMMacros
