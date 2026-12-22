// Crea la postazione di un iPad, con il suo utente di autenticazione.
//
// PERCHÉ È UNA EDGE FUNCTION E NON UNA SCHERMATA
//
// Il ruolo di una postazione non vive nella tabella `stations`: vive in
// `auth.users.raw_app_meta_data.station_role`, perché è di lì che `station_role()`
// lo legge dal JWT, ed è su quello che poggia OGNI policy RLS del progetto.
// Scriverlo richiede il service role. Un client con la chiave anon può fare
// `signUp` e creare un utente, ma quell'utente nascerebbe **senza station_role**:
// una postazione che non passa nessuna policy, cioè una schermata bianca.
//
// Quindi l'unico modo onesto è qui, dove la chiave di servizio c'è già.
//
// A DIFFERENZA DEI DUE WEBHOOK, QUESTA VUOLE UN JWT
//
// I webhook girano con `verify_jwt = false` perché chi chiama è un partner e la
// firma è l'unica difesa. Qui chi chiama è l'app, autenticata, e la funzione
// crea credenziali: si pretende un token valido E che venga da una postazione
// admin. Un endpoint che crea utenti senza controllare chi chiama è una porta
// aperta con scritto «entrate».

import { createClient } from "jsr:@supabase/supabase-js@2";
import { chiaveDiServizio, chiavePubblica } from "../_shared/chiavi.ts";
import { json } from "../_shared/verify.ts";

const RUOLI = ["cassa", "sala", "cucina", "admin"] as const;
type Ruolo = (typeof RUOLI)[number];

interface Richiesta {
  name?: string;
  role?: string;
  department?: string | null;
  email?: string;
  password?: string;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json(405, { error: "usa POST" });

  const url = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = chiaveDiServizio();
  const anonKey = chiavePubblica();

  // 1. CHI CHIAMA DEVE ESSERE UNA POSTAZIONE ADMIN.
  //
  // Si verifica con la chiave anon e il token di chi chiama, NON con quella di
  // servizio: con il service role `getUser` risponderebbe di sì a qualunque
  // token, che è esattamente il modo in cui questo controllo si annulla da sé.
  const authorization = req.headers.get("Authorization") ?? "";
  const token = authorization.replace(/^Bearer\s+/i, "");
  if (!token) return json(401, { error: "serve un token" });

  const comeChiamante = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: chiamante, error: erroreAuth } = await comeChiamante.auth.getUser();
  if (erroreAuth || !chiamante?.user) return json(401, { error: "token non valido" });
  if (chiamante.user.app_metadata?.station_role !== "admin") {
    return json(403, { error: "solo l'amministrazione crea postazioni" });
  }

  // 2. IL CORPO.
  let corpo: Richiesta;
  try {
    corpo = await req.json();
  } catch {
    return json(400, { error: "corpo non leggibile" });
  }

  const name = corpo.name?.trim();
  const role = corpo.role?.trim() as Ruolo | undefined;
  const email = corpo.email?.trim().toLowerCase();
  const password = corpo.password;
  const department = corpo.department?.trim() || null;

  if (!name) return json(400, { error: "il nome della postazione è obbligatorio" });
  if (!role || !RUOLI.includes(role)) {
    return json(400, { error: `ruolo non valido: uno fra ${RUOLI.join(", ")}` });
  }
  if (!email || !email.includes("@")) return json(400, { error: "email non valida" });
  // Otto caratteri è il minimo di GoTrue. Non è un PIN da tastierino: questa
  // password si digita una volta sola, quando l'iPad si accredita.
  if (!password || password.length < 8) {
    return json(400, { error: "la password è almeno otto caratteri" });
  }
  // La cucina senza reparto non riceverebbe nessuna comanda: il Kitchen Display
  // filtra su quello. Meglio dirlo adesso che scoprirlo a servizio iniziato.
  if (role === "cucina" && !department) {
    return json(400, { error: "una postazione di cucina vuole un reparto" });
  }

  const admin = createClient(url, serviceKey);

  // 3. L'UTENTE, con il ruolo nel metadato che le policy leggeranno.
  const { data: creato, error: erroreUtente } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true, // niente giro di conferma: la crea l'admin, di persona.
    app_metadata: { station_role: role },
  });
  if (erroreUtente || !creato?.user) {
    return json(400, { error: erroreUtente?.message ?? "utente non creato" });
  }

  // 4. LA POSTAZIONE.
  const { data: postazione, error: errorePostazione } = await admin
    .from("stations")
    .insert({ name, role, department, auth_user_id: creato.user.id })
    .select("id")
    .single();

  // Se la riga non entra, l'utente appena creato resta orfano: sarebbe una
  // credenziale valida senza postazione, cioè un accesso che non si vede da
  // nessuna schermata. Si annulla.
  if (errorePostazione) {
    await admin.auth.admin.deleteUser(creato.user.id);
    return json(400, { error: errorePostazione.message });
  }

  return json(201, { id: postazione.id, email });
});
