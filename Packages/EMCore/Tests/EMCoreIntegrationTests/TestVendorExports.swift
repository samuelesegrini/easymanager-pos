// Live integration helpers deliberately remain vendor-aware while the public
// EMCore interface does not. Re-exporting inside the test module keeps that
// implementation knowledge out of production sources.
@_exported import Supabase
