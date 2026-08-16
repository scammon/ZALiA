# ZALiA Online Co-op (up to 4 players)

## Context

ZALiA (`~/code/ZALiA`, cloned from https://github.com/ZA-LiA/ZALiA) is a single-player
GameMaker:Studio 1.4.9999 fan-recreation of *Zelda II*. The user wants to add **online**
co-op for up to 4 players, where each player runs their own client, has their own camera
(no split-screen), and can roam **independently** — players don't have to stay on the
same screen/room together.

The codebase has **zero existing networking code** and the player character is a true
engine-level singleton (`global.pc`, referenced in 236 script files). This plan scopes a
realistic path from that starting point to a working 2-player online MVP, with a clear
extension path to 4. This is a multi-session engineering effort, not a single patch —
the plan is phased so there's a testable milestone early and the highest-risk work
(shared-room combat sync) is isolated into its own phase.

### Key architecture facts this plan relies on (from codebase research)

- **Player object**: `Lonk` (`objects/Lonk.object.gmx`) — empty event sheet, all behavior
  attached dynamically. Created once via `PC_create(Lonk,0,0)` in
  `scripts/obj_start_Create.gml`, which does `global.pc = id` (`scripts/PC_create.gml`).
  It plugs into the same generic per-instance script-dispatch system
  (`scr_update`/`scr_draw`/etc. as instance variables, via `GameObject_create_1a()`) that
  every enemy already uses — **multiple simultaneous `Lonk` instances already work
  mechanically today** (proven by every enemy type supporting many instances via the same
  system). The blocker is entirely about *who gets targeted/followed*, not instancing.
- **RPG state (HP/MP/items/XP/keys/quests) lives on a separate singleton object `f`**
  (`objects/f.object.gmx`, `scripts/f_init.gml`), accessed via bare `f.hp` etc.
  (GameMaker's object-dot access implicitly resolves to "the first instance"). Session
  state lives in another singleton `g`. **Because each player will run their own separate
  OS process**, each client automatically gets its own independent `f`/`g` — no refactor
  needed to give each player their own HP/inventory memory space. The only question is
  whether we *synchronize* `f` across clients (shared party progress) or leave it fully
  local (see Phase 4).
- **Camera** (`scripts/set_view_xy_on_pc.gml`, `scripts/update_view_1.gml`,
  `scripts/rm_set_cam_1a.gml`) is hardcoded to `view[0]` and to `global.pc.x/y`. Since each
  client only ever needs to show its *own* player, **no multi-viewport work is needed at
  all** — we just need the camera to keep following "this client's own player," which,
  because of how `global.pc` is used (see Phase 3), requires no change in the common case.
- **Room transitions**: GameMaker 1.4's `room_goto()` is global to the whole process (one
  active room at a time) — this would have blocked *local* split-screen, but is a non-issue
  online, since each client's one active room is simply whatever room its own player is in.
- **Enemy/player combat funnels through ~8 shared "chokepoint" scripts**, not duplicated
  per-enemy: `collide_pc_body.gml`, `collide_pc_sword.gml`, `collide_pc_shield.gml`,
  `collide_pc_proj.gml`, `enemy_collide_pc_body.gml`, `PC_take_damage.gml`,
  `damage_gob.gml`, `dir_to_pc.gml`. These are the only places that need to learn about
  "more than one player" for combat to work correctly when players share a room.
- **Input** is already centrally abstracted (`Input.object.gmx` → `Input_Create.gml`,
  `Input_update1.gml`, `Input_update2a.gml` → unified `Input.Attack_pressed` etc. read by
  ~95 files) — irrelevant to networking directly, but confirms this codebase already uses
  the "dedicated persistent singleton manager object" pattern (`Input`, `HUD`, `f`, `g`,
  `p`), which is the natural place to hang a new networking manager.
- **No native high-level netcode** exists in GM:S 1.4, but it does expose raw
  `network_create_socket`/`network_create_server`/`network_send_packet`/async Networking
  event primitives — enough to build a small custom protocol on top of.

### Assumption to confirm with the user before/while building

This plan assumes **shared party progress**: when players are in the same room, they fight
the same enemies together and everyone sees the effects (a defeated boss counts for the
party, a pulled switch stays pulled for whoever else enters); this requires eventually
syncing key parts of `f`/quest-state, not just player position. The alternative — fully
independent per-player saves that merely visit each other's world with no shared
progress — is materially simpler (skip Phase 4 entirely) but changes what "co-op" means
here. Flagging this explicitly; happy to switch tracks if the independent-saves model is
actually what's wanted.

**Confirmed rule for XP and consumable rewards**: shared **while co-located, not globally** —
when an enemy dies or a jar/P-bag/1-up is collected in a shared room, every player currently
in that room gets the XP/resource, but solo pickups earned while apart stay with whoever
earned them (each player's `f.xp`/etc. is only ever written to by their own client;
co-located pickups just mean more than one client writes to its own copy for the same event).
This is a real-time combat/pickup-outcome rule, so it belongs with Phase 3's shared-room work,
not Phase 4's durable/retroactive world-state sync — see Phase 3 below.

**Confirmed rule for permanent items and keys**: shared **globally, regardless of
co-location** — see Phase 4. That leaves switches/chest-opened/boss-defeated/explored-map
flags as the only still-open part of the original "shared party progress" question.

## Recommended architecture

**Room-owner-authoritative, host-relayed, direct-connect "puppet instance" model:** (host
relays traffic between clients and stays the source of truth for durable shared save/quest
state in Phase 4; live combat authority for a given room belongs to whichever client's player
entered it first, host or not)

- One player's client opens a listen socket (**host**); others connect to it by IP:port
  (**join**). No dedicated server/matchmaking infra to build or host — this is a direct-
  connect model (LAN, or WAN with manual port-forwarding), same distribution shape as most
  indie co-op games without backend infra. Worth calling out to the user as a real
  limitation, not something to silently "fix."
- Each client's own `global.pc` **continues to mean exactly what it means today**: "the
  locally-controlled `Lonk` instance." This is the single biggest scope-reducer in this
  plan — camera, HUD, save-data access, room-transition/spawn logic (all ~230 of the other
  `global.pc` call sites *not* in the combat chokepoint list) need **no changes**, because
  each client is, from its own point of view, still running essentially single-player logic
  against its own `global.pc`.
- When a client's player enters a room another connected player currently occupies (or vice
  versa), **whichever client's player entered/triggered that room instance first is
  authoritative for its enemies/switches/drops** — not necessarily the host. (Earlier drafts
  of this plan said "the host is authoritative for rooms the host occupies," which breaks as
  soon as two non-host clients meet in a room the host isn't in — see the overworld-encounter
  case below, where that's the common case.) The host's real job is being the always-on
  relay hub other clients are connected to (only the host has a listen socket in the direct-
  connect model), so it forwards room-owner ↔ visitor traffic even for rooms it isn't part of
  — this is the Phase 6 "star-topology relay" capability, just needed from Phase 3 onward
  rather than deferred to 4-player scaling. The room *owner* spawns a lightweight **"puppet"
  `Lonk` instance** (a second real `Lonk`, flagged `is_puppet = true`) to represent the
  visiting remote player. The puppet isn't driven by `Input` or physics — a new driver script
  applies the latest received network snapshot (x, y, xScale/facing, `behavior`,
  `attack_phase`, animation frame) directly each step, then re-runs the *existing*
  hitbox-derivation scripts (`setCSOffsets.gml`, `update_cs_points_1.gml`) so
  `BodyHB_*`/`ShieldHB_*`/`SwordHB_*` are correct — reusing existing hitbox math instead of
  reinventing it. The visiting client, meanwhile, suspends its own local enemy simulation for
  that room and renders enemies/the owner's player from owner-sent snapshots instead, while
  its own `Lonk` remains fully locally-controlled (movement/camera/input unchanged) so it
  doesn't feel laggy to move.
- The **~8 chokepoint scripts** change from `with(global.pc) { ... }` to iterating over
  `with(Lonk) { ... }` (i.e. every currently-existing local-or-puppet `Lonk` instance in the
  room, of which there is normally just one) — mirroring the list-iteration pattern already
  used in `collide_pc_proj.gml` for the projectile list. This is a small, contained change,
  not a rewrite of 236 files.
- When players are apart (the common case for "independent free-roam"), **no networking
  touches gameplay logic at all** — each client just runs today's single-player code
  unmodified, and periodically broadcasts a small "here's my room + position" packet so a
  future minimap/party-status HUD element can show teammates' whereabouts.

## Phases

### Phase 0 — Prerequisites (user action, not something I can script)
- Acquire **GameMaker:Studio 1.4.9999** manually (README's linked YoYo Games downloads
  page; needs an account). I can edit the `.gmx`/`.gml` source directly without the IDE,
  but building/running the game to test requires it.
- Recommend the user create a feature branch and commit early/often — resource files are
  one-file-per-object/script XML, which diffs reasonably in git.

### Phase 1 — Networking foundation (no gameplay changes)
Add a new persistent singleton manager object `Net` (mirrors the existing `Input`/`HUD`
pattern): Create/Step/Async-Networking events calling `Net_Create()`, `Net_step()`,
`Net_async()`. Build:
- Host: `network_create_server`-based listen socket + a simple "Host Game" menu entry.
- Join: `network_create_socket`/`network_connect` + a "Join Game" menu entry (enter host
  IP/port).
- A tiny message-framing protocol (message type + payload) and a send/receive loop wired
  into `Net_step`/`Net_async`.
- **Milestone test**: two running game instances can connect over LAN and exchange a hello/
  ack message, visible via debug output.

### Phase 2 — Remote player visibility (still low-risk)
- Each client broadcasts its own state periodically: room name, x, y, xScale, behavior,
  attack_phase, animation frame, **chosen skin/tunic-color index** (see below).
- On receipt, if the sender's reported room matches the receiver's *own* current room,
  spawn/update a puppet `Lonk` instance (position-driven only, no combat yet, no hitbox
  recompute yet) so the two players can literally see each other move. If the room doesn't
  match, no puppet exists.
- **Tunic color picker at join time.** Good news: this doesn't need a new picker — the game
  already has one. `OptionsMenu` (`OptionsMenu_Create.gml`, `OptionsMenu_Main_update.gml`)
  already lets the local player choose their skin/tunic color, backed by `global.pc.dm_skins`
  and persisted via `save_game_pref.gml`/`load_game_pref.gml` (the code's own comment even
  calls it "each tunic color/armor" — `get_pc_skin_palette.gml`). Since each player is running
  their own separate client, they already have this available today with zero co-op-specific
  work. What's actually new: (1) surface that same picker as a step of the join/host flow
  (alongside the "Join Game"/"Host Game" menu entry from Phase 1) so it's part of *joining*, not
  something a player has to separately dig into Options Menu to find; (2) found a real
  rendering blocker while checking this — `draw_pc_skin.gml`, the shared draw-the-character
  script, is hardcoded `with(global.pc) { ... }`, so it always renders using the *local*
  player's own skin/gear regardless of which instance is actually being drawn. That needs to
  change to operate on the calling instance instead, or a puppet would visually show up wearing
  the local player's tunic color, not the remote player's chosen one — without this fix the
  broadcast skin index would have nothing to render with. Flagging, not deciding: whether to
  warn/prevent two players picking the identical color, since that would defeat the point of
  being able to tell players apart in a shared room.
- **Milestone test**: two players can walk into the same room and see each other's
  character on screen, moving in real time, and see nothing added/broken when apart.

### Phase 3 — Shared-room combat (the highest-risk phase — isolate it)
- Extend puppet `Lonk` instances with hitbox recompute (reuse `setCSOffsets.gml`/
  `update_cs_points_1.gml`) driven off networked state.
- Rework the ~8 chokepoint scripts (`collide_pc_body.gml`, `collide_pc_sword.gml`,
  `collide_pc_shield.gml`, `collide_pc_proj.gml`, `enemy_collide_pc_body.gml`,
  `PC_take_damage.gml`, `damage_gob.gml`, `dir_to_pc.gml`) to iterate `with(Lonk)` instead
  of hardcoding `global.pc`.
- On the room owner's client, when a puppet is present, enemy Step logic in that room is
  authoritative and its results (damage dealt to the puppet, enemy HP changes, deaths, drops)
  are sent back to the visiting client. On the visitor, local enemy Step logic for that room
  is suppressed in favor of owner snapshots.
- **XP sharing while co-located**: found the actual chokepoint — every defeated enemy grants
  XP through one shared script, `state_DROP_step.gml` (`f.xpPending += _XP`), not scattered
  per-enemy. On the room owner's client, when that fires for a kill that happened in a room
  with a puppet present, broadcast `_XP` to the visiting client(s) in that room alongside the
  existing damage/death results, and each applies `f.xpPending += _XP` to their own local `f`
  (per-process, so this is just "write the same number twice," not a shared/merged value).
  Solo kills earned while apart never broadcast anything, so they stay unshared automatically
  — no extra conditional needed beyond "is anyone else's puppet in this room right now."
- **Consumable rewards sharing while co-located**: same pattern as XP. `Item_update_1.gml`
  (the one shared item-pickup chokepoint, switched by item type) also grants the *resource
  effect* of magic jars (`g.StatRestore_timer_mp`), P-bags (an XP-rise bonus via
  `state_DROP`), and 1-ups (`lives++`). When one of these fires for a pickup in a room with a
  puppet present, broadcast the grant to the visiting client(s) so each applies the same
  resource bump to their own local `f`/state — "write the same thing twice," not a merged
  value — and solo pickups made while apart stay unshared with no extra conditional. This is
  scoped to the *reward*, not the world-placement bookkeeping — see the global-sharing bullet
  in Phase 4 for `f.dm_jars`/`f.dm_PBags`/`f.dm_1up_doll` (the "this exact pickup is used up,
  don't respawn it" flags), which need to be consistent regardless of who's present, not just
  who's co-located.
- **"[Player] found [item]" notification — this is new UI, not a hookup to something that
  already exists.** Checked: this codebase has no generic on-screen message for item pickups
  today (`Item_update_1.gml` only plays a sound and a palette flash; the one "YOU FOUND A
  MIRROR..." string that turned up in `init_data_dialogue.gml` is a specific NPC sign's
  hardcoded text, unrelated). The existing `DialogueWindow` singleton is modal and pauses
  gameplay — appropriate for NPC conversations, wrong for "your co-op partner picked something
  up" since the receiving player didn't do anything and shouldn't be forced into a blocking
  box. This needs a small new persistent singleton (same manager-object pattern as `Input`/
  `Net`/`HUD`) that draws a brief, non-blocking on-screen banner, triggered by the same
  network message as the sharing writes above — for permanent items (Phase 4) this fires for
  every connected player regardless of room, since those are globally shared; for consumable
  rewards (this phase) it's scoped to players co-located in that room. Needs a per-player
  display name to fill in `[Player]`; MVP default is "Player 1"/"Player 2" by join order, with
  a real nickname prompt as later polish. Also needs an item display-name lookup for `[item]`
  — didn't find an existing one (this game's inventory screen appears to be icon-only, no text
  item names), so that lookup table itself is new work, not something to wire into.
- **Heal spell affects all co-located players**: found the chokepoint — casting Heal doesn't
  set `f.hp` directly, it sets a gradual-regen timer (`update_spell_effects.gml`'s `SPL_LIFE`
  branch: `g.StatRestore_timer_hp += g.StatRestore_DURATION1`), which a separate per-frame
  ticker (`update_stat_restore.gml`, `adjust_stat(2,0)` every other frame) drains into the
  caster's own `f.hp` over time — the exact same "duration timer + gradual tick" shape as XP
  (`update_xp.gml`). That means the cleanest hook is the trigger, not the HP value: when the
  cast fires in a room with a puppet present, broadcast a lightweight "partner cast Heal"
  message, and each co-located client independently sets its *own* `g.StatRestore_timer_hp`
  and lets its own unmodified `update_stat_restore.gml` apply the regen locally — no HP
  numbers travel over the network, so there's no desync risk from timing/rounding. Only the
  caster pays the MP cost (already deducted upstream in `update_cast_spell.gml`, before
  `cast_spell()` even runs) — the party benefits, only the caster spends the resource, which
  seems like the natural co-op reading but is an assumption worth confirming. Same scope as
  XP/consumables: co-located only (heals whoever's in the room *when cast*), not global.
- **Boss HP/XP scaled by room headcount**: found the chokepoint — nearly every enemy,
  bosses included (`Boss` is a real parent object, `objects/Boss.object.gmx` →
  `parentName: Enemy`), gets its starting `hp` and `xp` from one shared init script,
  `GO_set_prop_values.gml` (`hp = g.dl_HP[|HP_IDX]; xp = g.dl_XP[|XP_IDX];`), called from
  every enemy/boss's own `_init2`-style script. Gate the multiply to Boss-derived objects only
  (the codebase's own `is_ancestor()`/`is_ancestor_()` helpers, already used the same way in
  `Boss_init_2.gml`) so regular enemies are untouched: `hp *= _PLAYER_COUNT; xp *=
  _PLAYER_COUNT;`. `_PLAYER_COUNT` is measured once, at boss-init time, as "the room owner's
  own player + however many puppets are currently active in this room" — the room owner
  already knows this exactly, that's what puppets represent, so no extra network round-trip
  is needed. Recommending the multiplier locks in at spawn rather than adjusting live if
  someone joins/leaves mid-fight (avoids the HP bar jumping around mid-battle, and avoids an
  exploit where partners leave/rejoin to manipulate remaining HP) — flagging as the
  assumption, not a settled requirement. Because `xp` is pre-scaled at the same init point,
  the XP-sharing chokepoint above (`state_DROP_step.gml`) needs no separate change for
  bosses — it broadcasts whatever `xp` already is, so the multiplied value rides along for
  free through the mechanism already planned.
- **Milestone test**: two co-located players can both damage the same enemy, see consistent
  HP/death, and both take damage correctly; a player who leaves the room reverts to full
  local single-player simulation with no leftover puppet state; consumable rewards, XP, and a
  cast Heal spell from that room are reflected in both players' own HP/inventory/XP, with a
  found-item banner shown to
  the player who didn't pick it up.

**Overworld encounters — joining a partner's battle screen.** Investigated the actual
mechanic (`Overworld_enc_spawn_update.gml`, `Overworld_enc_inst_update.gml`): when the
overworld's invisible "encounter instances" touch the player, the battle-screen room
(`_rm_name`) is looked up deterministically from biome + world-area + which map region the
player's row/column falls in (`dm_enc[?_dk]`) — it is **not** randomly generated per
encounter. The only randomized part is `g.encounter_type` (which monster group), chosen from
whichever invisible instance was touched. This is good news: two players standing in the same
overworld region already resolve to the *identical* battle room via existing single-player
code, so nothing needs to change there. What's missing is explicit joining:
- Player 2 shouldn't independently re-roll their own encounter when near player 1's fight —
  that could hand them a different `encounter_type` in what should be the same battle. Instead,
  add a "join nearby battle" trigger (prompt, or simple proximity) that fires when player 2 is
  close to a partner (via the Phase 2 position broadcast) whose broadcast state shows them in
  a battle room. Joining sends player 2 through the *existing* room-transition pipeline
  (`exit_owrc`, `g_Room_Start.gml`) with `_rm_name`/`enc_reen`/`encounter_type` sourced from
  the network message rather than rolled locally.
- This is exactly the "visitor enters a room the owner already triggered" case above — no new
  transport or authority mechanism needed, just this one trigger plus reusing the room-owner/
  puppet machinery already built for Phase 3.

### Phase 4 — Shared party progress (only if the assumption above is confirmed)
- **Confirmed rule for permanent items: shared globally, not just while co-located.** Unlike
  XP/consumables (Phase 3, co-located only), major items and keys are progression-critical and
  shared regardless of where each player is standing. Concretely, this is the `f.items`
  bitfield writes in `Item_update_1.gml` for the nine major items (candle, glove, raft,
  hammer, boots, flute, bracelet, cross, book) plus `f.dm_keys`/`f.key_count` for dungeon
  keys. When any of these fire, broadcast immediately to *every* connected client (not just
  those in the same room, via the host relay), and each applies the same write to their own
  local `f` — plus reconcile on (re)connect, since a client who wasn't even running yet when
  a teammate found something still needs it (send a "here's every permanent item/key the party
  has" snapshot as part of the join handshake, extending Phase 1's hello/ack). The
  world-placement bookkeeping for jars/P-bags/1-ups (`f.dm_jars`/`f.dm_PBags`/`f.dm_1up_doll`
  — "this specific pickup is used up, don't respawn it") belongs in this same globally-shared
  bucket, even though the resource reward itself (MP/XP/lives) stays co-located-only per
  Phase 3 — otherwise a player who wasn't present could find and re-collect an already-used
  pickup their teammate cleared.
- Identify the rest of the `f`/quest-state subset that should be shared (switches, chest-
  opened flags, boss-defeated flags, explored-map data) vs. kept per-player (HP/lives, since
  a party member dying shouldn't end the run for everyone) — still open, unlike items above.
- Route changes to the shared subset through the host (host-authoritative for world-state
  the same way it is for room combat) and broadcast them to connected clients so a change
  made by one player is visible to the other, including retroactively when a client later
  visits a room the host already changed.

### Phase 5 — Robustness polish
- Disconnect/reconnect handling (host leaves mid-session, client drops).
- Party status indicator (where are my teammates) using the Phase-2 position broadcasts
  even when apart.

### Phase 6 — Scale 2 → 4 players
- Host becomes a small star-topology relay (accepts up to 3 connections, relays each
  player's state to all others).
- Generalize the Phase-3 chokepoint iteration and puppet management from "one possible
  puppet" to "up to 3 possible puppets."
- Revisit HUD/party-status UI for more members.

## Verification

Each phase has a manual two-(or more)-instance LAN test described above — this codebase
has no automated test harness, and GML/GameMaker 1.4 doesn't have a practical headless
test runner, so verification here is inherently manual: run two compiled builds (or two
IDE "Run" sessions) side by side, host from one, join from the other, and walk through the
milestone behavior for that phase before moving to the next. Recommend not starting Phase 3
work until Phase 2's milestone is solid, since Phase 3 is where the real risk (desync,
double-simulated enemies, missed damage events) lives.

## Immediate next step

Start executing **Phase 1** (networking foundation) as the first coding session — it's
self-contained, testable, and doesn't touch any existing gameplay script, so it's safe to
build and verify before the higher-risk combat-sync work in Phase 3.
