# SoleXpro: how the laptops, phones and server talk (protocol 1)

Every SoleXpro app speaks the same messages. A new app (or a new version of one) follows this page.

## 1. Finding the laptop

There are three ways, and apps should try them in this order.

1. **Church server list.** When signed in, call `GET /api/prox/presenters`. It lists the laptops that checked in within the last 45 seconds. Each entry has the laptop's Wi-Fi `addresses`, its `port`, `features`, what is `live`, and whether it takes commands through the server (`relay`). People whose role has `live.control` also get the `pin`, so they can join without typing it.
2. **Wi-Fi announcements.** Every 2 seconds each laptop sends a UDP broadcast to port **4647**:
   `{"app":"SoleXpro","proto":1,"id":"sx-…","name":"Main laptop","port":4646,"version":"0.1.0"}`
   (SOLEDAYO X, the timer, does the same on 4547 with `"app":"SOLEDAYO X"`.)
3. **Typed address.** `GET http://<address>:4646/info` answers
   `{"app":"SoleXpro","proto":1,"port":4646,"needsPin":true,"name":"…","version":"…","features":["*"],"id":"sx-…"}`.

## 2. On the Wi-Fi: the hub (fastest, full detail)

Open a WebSocket at `ws://<address>:4646/ws` and send a hello first:

```json
{"type":"hello","role":"remote","app":"SOLEDAYO Connect","version":"1.0.0","proto":1,"name":"Ade","pin":"4821"}
```

| role | who | PIN |
|---|---|---|
| `remote` | a phone controlling the screens | yes |
| `operator` | a second laptop joined to this one (add `"lane"`: all, songs, scripture, media, support) | yes |
| `output`, `stage`, `led` | screens and stage displays | no |
| `viewer` | anything that only watches | no |

The laptop answers `{"type":"auth","ok":true,"canControl":true,"id":"c4","app":"SoleXpro","proto":1,"name":"…","version":"…","features":[…]}`, then sends `{"type":"state",…}` every time something changes:

- `live`: `text`, `group`, `itemTitle`, `black`, `logo`, `clearText`, `media`, `mediaType`, `theme`
- `items`: the service schedule `[{title, kind}]`, with `liveItem` being the index of the live one
- `slides`: the live item's slides `[{group, code}]`, with `liveSlide` being the live slide's index
- `isVideo`, `service`, and `led` when there is an LED wall

Commands: `{"type":"cmd","cmd":"next"}`. The available commands are `next`, `prev`, `goto {index}`, `item {index}`, `clear`, `logo`, `black`, `play`, `restart`, `fade`, `message {text}` (stage display), `screenmsg {text, style, color, seconds}`, `nametag {name, title}`, `bg {media}`, `clearbg`. Joined operators also have `op.live` and `op.chat`.

Other messages: `notice {text}`, `removed` (the laptop disconnected you), and `ping`/`pong` (send a ping every 10 s).

## 3. Off the Wi-Fi: through the church server

- The laptop checks in with `POST /api/prox/presenters/sync` every 2.5 s, or every 15 s when relay is off. It needs `live.control` or `outputs.manage` and sends `device, name, version, proto, addresses, port, pin, features, live, relay`. The answer carries the waiting `commands`.
- A phone sends `POST /api/prox/presenters/{id}/commands` with `{"cmd":"next"}`. Slide commands need `live.control`. `message` needs `stage.message`. Commands older than 30 s are dropped, so an old "next" never fires late.
- A phone polls `GET /api/prox/presenters/{id}` to see what is live (words and slide number only).
- When the laptop closes it calls `POST /api/prox/presenters/leave`.

## 4. Licences

The laptop sends the features its licence unlocks (`["*"]` means everything) in `/info`, in `auth` and to the server. Phones should hide what the church has not paid for. The laptop still checks every command itself.

## 5. Versions

`proto` goes up only when a message changes in a way an older app would misread. Adding a field doesn't need a new number. An app that sees a higher `proto` than it knows should still connect, and may tell the person to update.
