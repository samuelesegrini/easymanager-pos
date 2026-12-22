internal import EMCoreDomain
internal import Supabase

/// Le impostazioni del locale: una riga sola (`venue_settings`, `00042`).
struct SupabaseVenue: VenueBackend {
    let client: SupabaseClient

    init(client: SupabaseClient) { self.client = client }

    func settings() async throws(EMCoreError) -> VenueSettings {
        try await SupabaseFailureTranslation.read(client: client, operation: "venue.settings") {
            try await client.query("venue_settings").select("name, bill_footer")
                .single().execute().value
        }
    }

    /// - Throws: ``EMCoreError/notFound(_:)`` da una postazione non admin: la
    ///   policy non le fa trovare la riga, e senza rileggerla il salvataggio
    ///   sembrerebbe riuscito.
    func save(_ settings: VenueSettings) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "venue.save",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.query("venue_settings").update(settings)
                .eq("id", value: true)
                .select("name").single().execute()
        }
    }
}

extension Venue {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseVenue(client: client))
    }
}
