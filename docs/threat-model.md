# Threat model

What Kevin Tasks protects, from whom, and what it can't protect. It describes the
finished design. What is built so far is in the [README](../README.md).

## What we protect

- What a person's tasks say: titles, details, links and tags.
- When a person has to do what.
- The logins that the server gets: the Kevin login, Google's permission during an
  import, and the password and API token of a Habitica account.

## Who we worry about

| Who | What they could try | What stops them |
|---|---|---|
| Anyone on the internet | Reach the service | Run it on your own network and VPN only. Every call but the health check needs a Kevin login, or the secret of Kevin's services |
| Someone recording traffic now to decrypt later with a quantum computer | Read tasks on the way between phone and home | A VPN with a per-device preshared key; TLS 1.3 with X25519MLKEM768 where the phone and the ingress support it |
| Another person in the household | Read or change someone else's tasks | Every query asks for the signed-in person's rows only. Someone else's task is "not found". Tests make the calls as two people |
| Hostile words in a task | Run code, or load something from the internet | Flutter draws them as plain text: no web view, no remote pictures. Only `http` and `https` links open, in the browser or, for one to an email, in Kevin Email |
| Something in the cluster that poses as one of Kevin's services | Read or change a person's tasks | Those few calls need the secret that Kevin's services share, and are off without it. They name one person, who must be allowed to use the app |
| A hostile repeat rule | Keep the server busy forever | Only a few parts of a rule are allowed, and each has limits |
| Someone who gets hold of the Google access token | Read the person's Google tasks | It can only read tasks and ends after about an hour. The server gets it from Google and lends it to the person's phone, which sends it back with each call of the import. It is in no file, store or log |
| A stranger with the public app and their own server | Import with this household's project at Google | The phone only gets a one-time code, and Google swaps it only together with the secret of this server's own client. A server that shows the app this client's ID without the secret gets nothing, though Google may still ask the person first and count them. Apps from before this rule still take a token without it |
| Someone who wants the Habitica password or API token | Take over the Habitica account | The password goes through the home server to Habitica once, and is in no file, store or log. The API token gives full access too. It is sealed in the store, and the app only has it while the person connects the account |
| A stolen phone | Read the kept tasks, or reminders on the lock screen | The copy is sealed with a key in the Android Keystore. A locked phone shows that there is a reminder and not its title, unless Android's settings allow it. The Kevin login can be revoked in LibreChat |
| Another app on the phone | Ask for the login, or pose as a Kevin app and lend a false one | Both sides check that the other is a known Kevin app signed with the same key |
| A stolen backup disk | Read the store | Titles, details, links, tags and people's names are sealed with AES-256-GCM. The key is in a Kubernetes Secret, not in the backup |
| Someone with the server's logs | Learn what people do | Logs and metrics hold the kind of call and hashed ids. Never titles, details, links, tags or addresses |

## What the server can see

The service holds the store's key, so while it runs it can read every task. Nothing goes
to a cloud service unless the person starts an import from Google or connects Habitica.

## What it can't protect

- Dates, times, repeat rules, stars and the order of tasks are readable in the store,
  because the server has to sort and search by them. A stolen backup shows when something
  is due, but not what.
- Google learns that you import your tasks, when, and your home's address.
- Anyone who can read the cluster's Secrets can read the store's key, and the secret of
  Kevin's services.
