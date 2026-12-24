# 🐕 DogApp — Piattaforma Partecipata per la Convivenza Urbana a 6 Zampe

> **Un'anagrafe geo-residenziale di quartiere nata dall'insegnamento etologico di Kalev per vivere l'isolato in sicurezza, armonia e rispetto reciproco.**

### 🎯 I Pilastri del Progetto
1. 📜 **Educazione Etologica Familiare:** I 12 Comandamenti di Kalev per una crescita serena in casa e nel territorio.
2. 📍 **Censimento dell'Isolato & Orario Incontri:** Mappa dei cani residenti (taglia, sesso, carattere) e fasce orarie delle passeggiate abituali per pianificare uscite tranquille.
3. 🔴 **Traccia Calore Femmine in Corso:** Radar preventivo temporaneo per evitare zuffe e disagi tra maschi interi nel vicinato.
4. 🐱 **Prevenzione Conflitti Cani-Gatti:** Mappatura dei felini residenti (balconi, cortili, colonie) per scongiurare inseguimenti.
5. 🚨 **Allerta Smarrimenti:** Rete di soccorso e ricongiungimento tempestivo geolocalizzata nel raggio dell'isolato.

🌐 **Web App attiva su GitHub Pages:** [avvstancamarcello.github.io/dog-app](https://avvstancamarcello.github.io/dog-app/)

### Layout responsive
Il banner iniziale adatta i testi alla larghezza disponibile: su smartphone la navigazione si dispone su tre colonne, mentre su desktop i nove pulsanti occupano una riga e i due messaggi introduttivi si affiancano quando c'è spazio. «MARCIA SCOUT con Kalev» apre il prologo con l'inno in PDF e riporta alle 12 pillole; il link nel pop-up permette di aprire il PDF separatamente. Il pulsante Libro apre la pagina integrativa «Il cane di Gesù» e richiede una connessione. Con «Condividi DogApp» si può condividere l'app tramite il dispositivo oppure copiarne il link. «Volantino con QR» apre la presentazione stampabile, disponibile anche da scaricare in PDF. Su schermi bassi il banner scorre con la pagina per lasciare accessibile il contenuto.
Anche i contenuti e i moduli si adattano alla larghezza disponibile, mantenendo la dimensione del testo impostata.

Il volantino è in `volantino.html`; il PDF `volantino-dogapp.pdf` va rigenerato quando cambia il contenuto, stampando la pagina in formato A4 senza intestazioni e piè di pagina. Il QR locale `icons/dogapp-qr.png` punta a `https://dogapp.it/` e va aggiornato se cambia l'indirizzo pubblico.

### Installazione e uso offline
DogApp può essere aggiunta alla schermata iniziale dal menu del browser su un dispositivo compatibile. Dopo la prima visita online, la pagina e le note salvate nel browser sono disponibili anche offline. La mappa e i suoi dati esterni richiedono una connessione; font e altri contenuti esterni potrebbero non essere disponibili offline. L'installazione e il funzionamento offline richiedono HTTPS o localhost.

### Database condiviso (Supabase)
Per rendere pubbliche le foto e la mappa tra tutti gli utenti: creare un progetto Supabase (regione UE), abilitare *Anonymous sign-ins*, eseguire `supabase/schema.sql` e poi `supabase/schema_v2.sql` (profili verificati, messaggi anonimi tra proprietari, professionisti: veterinari, addestratori, tolettatori, dog sitter) e `supabase/schema_v3.sql` (calendario delle esposizioni canine) e `supabase/schema_v4.sql` (link giuridici dell'Angolo della Legge: si aggiungono dal Table Editor, tabella `legal_links`) e `supabase/schema_v5.sql` (quartiere e condominio degli animali, ricerca del branco per città, quartiere, edificio) e `supabase/schema_v6.sql` (ricerca anche per via/piazza) e inserire `SUPABASE_URL` e `SUPABASE_ANON_KEY` in `index.html`. Senza queste chiavi l'app funziona solo con i dati locali del browser.

Per abilitare il recapito veterinario eseguire anche `supabase/schema_v7.sql` nel SQL Editor. Il nome e telefono professionale sono facoltativi e pubblici solo sulle schede pubbliche, dopo conferma dell'accordo del veterinario; possono essere rimossi dal registrante o con il PIN. Senza database condiviso non è possibile pubblicarli.

Per consentire la cancellazione delle schede eseguire anche `supabase/schema_v8.sql`. Dalla foto del cane nella galleria, scegliere «Sono il proprietario», inserire il PIN e confermare la cancellazione definitiva. Vengono eliminati anche foto, dati privati, recapito veterinario e messaggi collegati.

La residenza del cane (via e città) si dichiara esplicitamente e può essere modificata solo dal registrante o da chi conosce il PIN consegnato alla registrazione (blocco di 15 minuti dopo 5 tentativi errati). Foto e nome sono pubblicati solo con il consenso dell'utente; nome, cognome ed email del proprietario non sono mai pubblici.


Il badge ✓ dei profili verificati si assegna a mano nel SQL Editor dopo il controllo sull'anagrafe: `update pets set verified = true where id = '...';` (stesso per `pros`).
