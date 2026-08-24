# Integration Incubator

These modules are research artifacts, not `EasyManagerKit` 0.1.0 products. They
are intentionally absent from the root package manifest and carry no source or
binary compatibility promise.

The current material covers a shared integration vocabulary plus early
Deliverect, TheFork, and Reserve with Google parsers. The recorded payloads also
feed the private Edge Function harnesses so server-side parsing can be checked
against the same examples.

## Graduation criteria

An integration can become a public package only after all of these are true:

- at least one real downstream consumer uses it outside the EasyManager app;
- the provider contract and permitted API usage have been reviewed against a
  current partner agreement;
- authentication, signing, credential rotation, and secret storage have an
  explicit production design;
- webhook replay, idempotency, ordering, and partial-failure behavior are
  specified and covered by tests;
- recorded or provider-supplied contract fixtures cover every supported event;
- an end-to-end sandbox test proves inbound and outbound workflows;
- the API has its own versioning, documentation, support, and release owner;
- the module depends only on public EasyManagerKit products or standard
  libraries, never on the private app or Supabase client implementation.

Until then, changes here may be destructive and should be validated with
`scripts/check_edge_functions.sh` when the private Supabase harness is
available.
