> **Owner direction (2026-12-05): add content, don't slow content.**
> The slow-down parts of the first economy pass were reverted: prices, relay
> costs, part tier thresholds (back to 500 / 1800), rewards and crow payouts
> are back to the original, faster pace. Kept: the anti-farm rules (hoop
> trails and hive tunnel runs pay in full once, repeats only pay for
> improvement) and a generous cap on absurd ambient crystal rolls (150, x3
> at depth). Playtime should grow through new content (regions, quests,
> POIs, wildlife), not through stretched unlocks. The milestone tables
> below describe the reverted "slow" variant and are kept for reference.

# Drone Adventure economy

One currency: crystals. Carried crystals live in `drone.inventory["crystals"]`
and drop where you die. The bank (`"bank"`) is safe: deposit or withdraw at the Candy City bank
(bank_ui.gd) or the safe of the home hobby shop (its VAULT button), both
the same window (features/shop/bank_panel.gd). Every shop
and repair charges carried crystals first, then the bank.

The numbers below are the tuned values from the economy pass (December 2026).
The simulation behind them is `/tmp/claude-1000/s/835399538885/scratchpad/econ/sim.py`. It is
easy to re-run, and its model is described under "Simulation".

## Design targets

- First purchase within about 5 minutes, and the first video upgrade (VTX 1)
  around 10 minutes, as the third campaign objective asks.
- The map opens in stages: the meadow relay, then VTX 1, the ground relays
  and antenna 1 (minutes 6 to 100), VTX 2 (about 60), the Cloud Mast and the
  Sky City (about 135), antenna 2 and VTX 3 (about 160), and the Sky City
  relay for the Mothership (about 190).
- Tier 2 parts in mid-game (about 110 minutes), and tier 3 parts late (about
  250 minutes).
- No repeatable source over about 40 crystals/min, and nothing you can
  replay forever at full pay. The best farm (medicine deliveries, 36/min)
  would need about 7 hours to buy everything.
- Each new area pays for the next step, and nothing pays a fortune at the
  end when there is nothing left to buy.

## Sources

"Decent pilot" rates include travel. One-time means once per save.

### One-time

| Source | File | Pays (new) | Was | Gate |
|---|---|---|---|---|
| Objective: Learn to fly | features/campaign/campaign.gd | 50 | 25 | none |
| Objective: Meadow Ridge relay | campaign.gd | 100 | 75 | 20 to repair |
| Objective: Upgrade video link | campaign.gd | 100 + 2 beacons | same | first VTX or antenna |
| Objective: Light up the caves | campaign.gd | 150 | 200 | 2 beacons below y -99 |
| Objective: Sky City relay | campaign.gd | 300 | same | Cloud Mast, city, 700 to repair |
| Objective: Defeat the Mothership | campaign.gd | 1000 | same | Sky City relay, climb above 750 m |
| Mothership drop | ufo.gd | 100-300 (repeatable, has a cooldown) | same | same |
| Race medals (silver/gold) | features/missions/course_data.gd | Meadow 60/150, Treeline 120/300, Valley 200/500 | same | none |
| Caches (total 3,550) | features/exploration | Crashed Saucer 6x50, Radio Tower 5x60, Forgotten Stash 5x50, Sky Shrine 5x100, Rooftop 6x80, Cave Mouth deep 8x80, Elder Tree 6x80, Lighthouse 6x100 | 4,420 | range or relay per site (see Gates) |
| Lost drone parts (6) | features/exploration | perks, no crystals | same | landmarks |
| Indoor crystals (house, barn, silo) | features/indoor | about 440 (table value x0.6) | 737 | at the pad |
| Indoor secrets (3) | features/indoor/indoor.gd | 100 each | 250 | at the pad |
| Cabins (2 crystals each) | features/cabins/cabins.gd | porch 10-25, inside 30-60 (about 62 per cabin) | 25-60, 80-160 (about 162) | any cabin in signal range: about 6 at the start, 40 or more fully upgraded |
| Hoop trails, first finish | features/hoops/hoop_rules.gd | seconds early x (1-5) + finish bonus 5-25 (about 15-45 per trail) | bonus 5-30 | any trail in range, harder further out |
| Hive tunnel runs, first finish | features/hive | difficulty (2/3/4.5) x seconds under par (about 35/55/70) | same | beacons |
| Hive nodes (6) | features/hive/hive.gd | 3 x (30 + 0.35 x depth): about 220-330 each, 1,670 in all | 3 x (40 + 0.6 x depth), 2,655 in all | beacons, antenna |
| Hive Heart | features/hive/hive_heart.gd | 6 x 250 = 1,500, plus a perk | same | all nodes, deep beacons |
| Duck family | features/animals (not changed here) | 30-60 + 20 power | same | none |
| POI (being built, not changed) | features/poi | gaps 15-30 each, hidden crystals 20-50, discovery 10, lookout landing 100, trials paid against your personal best (about 1,100 in all) | n/a | 6 sites |

### Repeatable (decent pilot, crystals/min)

| Source | Rule | New | Was |
|---|---|---|---|
| Medicine delivery | (6 + 0.15/m) x 1.6 x condition, x1.5 on time | about 36 | about 87 |
| Parcel delivery | (6 + 0.15/m) x condition, x1.5 on time | about 30 | about 57 |
| Race repeats | base every finish, double for a new best: 15/20/25 | 13-14 | up to 27 |
| Hoop trail repeats | only seconds beyond your best, plus 1-4 | about 3 | about 34 (full pay every time) |
| Hive tunnel repeats | only seconds beyond your best (capped at par), plus 2 x difficulty (4/6/9) | about 9 | 77-150 (full pay every time) |
| Hive geodes | 13 geodes, 3 crystals each: 0.15 x depth (heart 80), respawn every 30 min | at most about 53 averaged, late game | about 234 (0.5 x depth, heart 200, every 20 min) |
| Balloons (above 200 m) | basket crystal + 1-2 x 5-20 | about 16 | about 50 |
| Ambient crystals (instancers) | crystal.gd: `min(int(rand(1..200)/rand(1..100)) + 1, 60)`, x1-2 underground, x2 in a basket | under 5 (sparse: about 8 surface crystals within 150 m of the pad) | same mean, but tail up to 201 (640 deep) |
| Mini UFOs | 1-3 each | trivial | same |
| Mothership again | 100-300 per kill, with a cooldown | about 20 | same |
| **Crows** (world.gd:178, **not changed**) | 20-100 per crow shot | **0.4 crows/min = 24/min; deliberate hunting is 100+/min** | same |

## Sinks

| Sink | Price (new) | Was | Total (new) |
|---|---|---|---|
| VTX (3 levels, price x level) | 200 / 400 / 600 | 250 / 500 / 750 | 1,200 |
| Antenna (2 levels) | 450 / 900 | 400 / 800 | 1,350 |
| Relays | meadow 20, north 60, west 90, east 150, Cloud Mast 300, Sky City 700 | 20/60/80/120/160/200 | 1,320 |
| Relay beacon (consumable; about 12 bought for the whole hive) | 50 | 60 | about 600 |
| ~~Extra power cell~~ (retired 2026-12-06: capacity is battery parts now; old saves are refunded 300 x level, summed, to the bank, plus the same as garage credit) | | 300 ... 3,000 | |
| Tier 1 parts | bi-blade 100, Featherlite 100, Cruiser 180, Featherweight 250 | 150, 120, 180, 250 | 630 |
| Tier 2 parts | 400-600 (unchanged) | | 2,500 |
| Tier 3 parts | 1,100 / 1,200 / 1,400, aero frame 1,000, Aegis S3 shield 1,300 | | 6,000 |
| Shield generators (new slot) | S1 200 (tier 1), S2 600 (tier 2) | | 800 |
| Tier 4 parts (garage value 4,500) | Vortex props 2,200, Hyperion motors 2,600, race pack 2,000, Titan 750 pack 2,400, Carbon Dart frame 2,400, Aegis S4 shield 2,400 | | 14,000 (the new long-tail sink) |
| Lander skin, land gun, wrecking ball, laser | 150, 600, 1,000, 1,600 | laser 2,000 | 3,350 |
| Grabber claw, paintball launcher, shock pulse, homing darts, Anti-Grav Grapple (claw upgrade) | not sold: the claw comes with every drone; the other four are story unlocks handed over by bosses (`drone.gun.grant_weapon(key)`, features/combat/gun.gd) | | 0 |
| Prop repair | 12 per prop, at most 36 | 20, at most 60 | about 1.5/min of flying |
| Chihuahua restitution | 100 (situational) | same | |

Everything except tier 4 and consumables adds up to about 19,000; with
tier 4 (the late-game sink that replaced the 11,000-crystal extra power
cell) it is about 33,000. Tier 4 unlocks at a garage value of 4,500,
roughly when the tier 3 parts are bought: late, but on the original pace.

Parts vs upgrades: PARTS are swappable hardware (props, motors, batteries,
frames, shield generators; features/parts/parts_data.gd). UPGRADES are
permanent perks and gear (VTX, antenna, guns, skin) and consumables.

## Gates

| Gate | What opens |
|---|---|
| Start (400 m home relay) | Pad, farm buildings, races, deliveries, nearby hoops and cabins, Sinkhole shaft |
| Meadow Ridge relay (20) | Crashed Saucer and the north-east |
| VTX 1 (x1.35) | The objective (100 + 2 beacons), Radio Tower, more trails and cabins |
| Two beacons underground | Caves objective, Forgotten Stash, the hive entrances |
| North, West and East relays (60/90/150) | Ground coverage out to about 800-1,000 m with upgrades, Cave Mouth |
| Tier 2 parts (garage value 1,500; was 500) | Turbo props, 23k motors, 450 and HV packs, Brawler frame |
| Antenna 1 (x1.3, depth 30 m) | Deeper caves, hive galleries; Elder Tree with VTX 1-2 (needs about x1.75) |
| Cloud Mast (300) | Portals to the Sky City, city shop, Sky Shrine, Rooftop Cache, balloon sky |
| VTX 2/3, Antenna 2 | Lighthouse (needs about x2.4), the far ring of hard trails and cabins, the Heart's depth |
| Tier 3 parts (garage value 4,500; was 1,800) | Stormcutter, Screamer, 550 HV |
| Sky City relay (700) | Covers the sky above the city: the Mothership |
| Six hive nodes + about 14 beacons | Hive Heart |

Garage value counts every shop unlock, upgrade level and part
(features/shop/catalog.gd `garage_value`).

## Intended journey (decent pilot, simulated, assuming the suggested crow fix)

| Minute | Milestone | Balance after |
|---|---|---|
| 1.5 | Learn to fly (+50) | about 30 |
| 6 | Meadow relay (-20 +100); first purchase (bi-blade props, 100) | about 80-180 |
| 12 | VTX 1 (200); objective +100 and 2 beacons | about 60 |
| 15-55 | Silo, house and barn crystals, Crashed Saucer, Meadow silver, Featherlite, extra power 1, Featherweight frame | 100-600 |
| 41 | Antenna 1 (450) | about 80 |
| 60 | Caves objective (+150), Forgotten Stash; VTX 2 (400) | about 80 |
| 80-105 | Treeline silver, North/West/East relays, Radio Tower | 300-600 |
| 113 | First tier 2 part (HV pack 600), then Turbo props and 23k motors | about 100 |
| 123-150 | Cave Mouth deep cache, hive mouth node, Cloud Mast (300), Sky Shrine, Rooftop | 100-700 |
| 157-161 | Antenna 2 (900), VTX 3 (600): the whole map is open | about 0-400 |
| 188 | Sky City relay (700, +300) | about 700 |
| 215 | Hive galleries (3 nodes + geodes, about +1,250); laser | about 500 |
| 234 | Lighthouse (+600) | about 800 |
| 249 | Mothership (+1,200); first tier 3 part | about 550 |
| 295 | Hive Heart (+1,500 + geodes); last tier 3 part | about 900 at the end |

A completionist reaches the Heart at about 320 minutes, buys every part and
weapon, and spends the rest on extra power levels 4-9. They never need to
farm: about 30 cabins and 70 hoop trails fill the gaps.

## Simulation (before and after)

The simulation steps one minute at a time. The player does the next
reachable one-time content in journey order, roams cabins and hoop trails
for about 30% of their time, and buys from an ordered wishlist. If nothing
new is reachable or affordable, they farm the best repeatable source. The
decent player gets about 75% of the indoor crystals, silver medals and 40% of
the cabins and trails. The completionist gets everything.

Milestone minute (balance after):

```
crows as found (0.4 crows shot per minute x 60 = 24/min)
milestone                 OLD decent     OLD compl.     NEW decent     NEW compl.
first purchase              6 (104)        3 (92)         3 (47)         3 (78)
VTX 1                       7              7              6              6
Antenna 1                  25             26             25             26
VTX 2                      32             35             32             35
first tier-2 part          57             60             63             67
Antenna 2                  89            102            113            123
VTX 3                     104            129            115            147
Sky City relay            188            200            188            240
first tier-3 part         153            184            171            220
Mothership                249 (5482)     280            249 (2476)     280
Hive Heart                295 (12693)    348            295 (7228)     348
end balance            12,693         10,053          7,228          5,850

with the suggested crow fix (7 per crow)
milestone                 OLD decent     NEW decent     NEW compl.
first purchase              6              6              3
VTX 1                       7             12             11
Antenna 1                  25             41             44
VTX 2                      32             60             67
first tier-2 part          57            113            113
Antenna 2                  89            157            181
VTX 3                     104            161            222
Sky City relay            188            188            (357: buys every want first)
first tier-3 part         153            249            285
Mothership                249 (5482)     249 (1652)     374
Hive Heart                295 (12693)    295 (2930)     318
end balance            12,693            930             90
farming minutes             0              0              0
```

Before the pass, the map was fully open (VTX 3 and antenna 2) by about 100
minutes, and tier 3 parts came at about 150. The hive (8,500 crystals in
nodes and the first geode cycle) and the Mothership then dumped crystals into
a save with nothing left to buy: 12,700 unspent. On top of that, three
repeatable sources each paid 77-234 per minute forever.

After the pass, with crows fixed, the range upgrades come at about 12, 41,
60, 157 and 161 minutes, tier 2 at about 113, tier 3 at about 250, and the
end balance is about 900. No farming stretch appears in either run. If crows
stay at 20-100, everything comes about 30-45% sooner and the end balance is
about 7,000. Crows are now the largest single knob.

## Not changed (owned elsewhere): suggestions

- **Crows, world.gd:178** `add_crystal_to_world(randi_range(20,100), ...)`.
  51 crow spawners stream within a few hundred metres of the pad (8 within
  150 m). They chase you, they respawn with their terrain block, and the
  player starts with a gun. Suggest `randi_range(3, 12)`.
- **Ducks** (features/animals/duck_family.gd:144) give 30-60 + 20 power per
  family. That is fine if each family pays once per save. If families
  respawn, use 20-35.
- **Flock** (flock.gd:181) gives 20 power and no crystals. Fine; up to 5
  crystals would be acceptable.
- **POI** (features/poi): trials already pay only against your personal best
  (the same rule as here). Gaps 15-30, hidden crystals 20-50, lookout landing
  100: about 1,100 in all, one-time. That fits the curve.

## Quests (features/quests, side stories)

All one-time per save except the odd job. Paid into carried crystals, step
rewards as each step is done and the chain reward at the end. Tuned to the
owner direction above: generous, and most chains open right after "Learn to
fly", so there is always something to do. Data: features/quests/quest_data.gd.

| Chain (giver) | Opens | Steps | Pays | Also |
|---|---|---|---|---|
| Kim's Special Orders (Kim) | Learn to fly | 5 | 40 + 70 + 90 + 150 = 350 | Parcel Orange LED |
| Coach Ray's Academy (Coach Ray) | Learn to fly | 7 | 30 + 40 + 60 + 80 + 120 + 250 = 580 | Blue Ribbon LED, title "County Fair Champion" |
| Doc Pell's House Calls (Doc Pell) | Learn to fly | 6 | 60 + 80 + 100 + 120 = 360 | perk Doc's Field Kit (+20% landed recharge) |
| Where's Biscuit? (Hank) | Learn to fly | 6 | 20 + 20 + 20 + 150 = 210 | Corgi Gold LED |
| Golden Hour (June) | Learn to fly | 6 | 50 + 50 + 75 + 100 + 150 = 425 | Golden Hour Pink LED; opens the odd job |
| Gus's Prototype (Gus) | Learn to fly | 5 | 50 + 50 + 100 + 150 = 350 | Workbench Cyan LED, perk Hummingbird Bearings (-7% motor draw) |
| Milo's Plane (Milo) | Learn to fly | 6 | 30 + 50 + 70 + 100 = 250 | Milo's Rainbow LED, title "Milo's Hero" |
| Marge I: Rings in the Alfalfa (Aunt Marge) | Learn to fly | 5 | 60 + 80 + 60 + 150 = 350 | Probe Green LED |
| Marge II: The Hum Below | Marge I + caves lit | 4 | 100 + 300 = 400 | story |
| Marge III: Harvest Moon | Marge II + Sky City relay | 5 | 600 (after the Mothership and the Hive Heart) | Tinfoil Chrome LED, title "Defender of the Umpqua", perk Tinfoil-Lined Cell (+6% battery) |
| **Total** | | 55 | **3,875** | 8 LED kits, 3 titles, 3 perks |

About 2,000 of it (the seven early chains, step rewards included) is
reachable in the first hour or two with the home relay alone (June's last
photo wants a relay or VTX 1); Marge II and III pay as the campaign gets
there.

Repeatable: **June's Shot of the Day** (after Golden Hour), one photo of a
landmark near the farm, 30 crystals, then a 240 s cooldown (one in-game
day): at most 7.5 crystals/min.

## Regions (features/regions)

Two regions beyond the home valley, opened by relay chains from the existing
ground relays. They are mid-to-late game: the chain hops are about 450-800 m,
sited so a drone on each pad has a comfortable link at a x1.7 video
multiplier for the canyon (VTX 2, or VTX 1 + Pagoda) and x2.2 for the coast
(VTX 2 + Pagoda). That is a range requirement, not a price gate: the relay
costs sit in the same 20-200 band as the home relays.
Playtime comes from the places and the things to do in them.

| Region | Where | Chain (cost) |
|---|---|---|
| North Umpqua Canyon | north, 1.5-3.4 km (basalt gorge on the valley river) | North Fields -> Little River 60 -> Canyon Mouth 90 -> Rimrock 120 -> Narrows 150 (420) |
| Coast Range | west, 1.9-4.7 km (forested ridges, crest about y +290, 340 m above the valley) | West Hollow -> Calapooya 70 -> Elkhead 100 -> Coast Fork 140 -> Windy Summit 180 (490) |

### One-time rewards per region

| Source | Canyon | Coast | Rule |
|---|---|---|---|
| Regions-track objectives (campaign.gd `REGION_OBJECTIVES`) | 150 + 150 + 250 | 150 + 150 + 250 | relays done, run finished, nest cleared; any order |
| Landmarks (3) | 3 x 50 | 3 x 50 | discovery banner, once |
| Collectibles (8) + set bonus | 8 x 40 + 200 | 8 x 40 + 200 | obsidian shards / survey benchmarks |
| Hive outpost nodes (3) | 3 x 3 x 40 = 360 | 360 | dropped as crystals |
| Outpost warden | 6 x 100 = 600 + perk | 600 + perk | Mist Condenser (+30% in-flight recharge) / Storm Vane (coast gusts -45%, all wind -15%) |
| Signature run, first finish | 4.0 x s under par (par 179 s) + 60 | 4.5 x s under par (par 257 s) + 70 | about 150-300 for a good pilot |
| **Total** | **about 2,350** | **about 2,450** | net of relays: about 1,900 / 1,950 |

The procedural hoop trails (features/hoops) also spawn in both regions at
maximum difficulty (5 stars), about 40-70 more trails at 25 + 5 x seconds
early on their first finish.

### Repeatable

| Source | Rule | Rate |
|---|---|---|
| Canyon Run / Ridgeline Run repeats | only seconds beyond your best x difficulty, plus 4 | about 1-3/min once you have a good time |
| Everything else in the regions | once per save | 0 |

So the regions add no farm. A decent pilot clears both in about 3-4 hours
and banks about 3,800 net crystals (about 9-10 more power-cell levels, or
the tier 3 parts and the laser). That is generous on purpose: exploring them
should feel rewarding.

## Sky City (the Candy City, features/candy_city)

Added December 2026. Everything up there pays once per save; nothing is
farmable. State lives in `inventory["candy_city"]`.

| Source | Pays | Rule |
|---|---|---|
| Research jobs (5) | 120 / 100 / 150 / 80 / 130 = 580 | once each (`jobs`) |
| Rival races (4) | 60 / 120 / 200 / 350 = 730 | first win in full; later wins pay 3 per second beaten off your own best, capped at a third of the reward; a win that is no new best, or a loss, pays nothing (`races`) |
| Easter eggs (63) | 10-40 each, the jawbreaker 250: about 1,190 (18 originals about 700, 45 house and toy finds 492) | once each (`eggs`, `jaw`) |
| Second batch of finds (121) | 8-40 each, set bonuses 80-100: about 2,220 | once each (`eggs`); seven need the paintball launcher or shock pulse |
| Prize candy | about 60 props drop one 4-12 crystal (a few 25) | each prop id pays once (`prizes`); props come back after 4 minutes but stay empty |

| Sink | Price |
|---|---|
| Sugar-Coat Cloak (part, slot "cloak", candy shop only) | 3,200 (tier 2), +8 % motor draw and +2 % weight while fitted (about 20 s less hover on the stock pack) |

About 2,400 crystals of one-time income against a 3,200 sink, at the point
where the Sky City relay (700) and tier 3 parts are also waiting.

## Replay: completion rewards and valley events (features/replay)

| Source | File | Pays | Rule |
|---|---|---|---|
| Area at 100 % (10 areas) | features/replay/completion_data.gd `AREAS` | 200-500 each, 3,000 in all | one-time per save (`replay.rewarded`); late-game by nature |
| Valley events (11) | features/replay/events.gd, `events/ev_*.gd` | 40-70 on the first win of each | repeat wins pay 60 %, then 40 % (`PAY_REPEAT`); only a win pays; 5-9 min of real time between events (saved as a unix time, so reloading does not skip it); never the same event twice in a row or within 25 min. About one event per eight minutes: under 10 crystals/min |
| Meteor shower leftovers | events/ev_meteors.gd | at most 6 ordinary crystals of 2-5 | per shower |

Ghosts (features/replay/ghosts.gd) pay nothing.

## Sutherlin finds (features/town/town_finds.gd)

Added December 2026. All one-time, saved in `inventory["town_finds"]`.

| Source | Crystals | Notes |
|---|---|---|
| House stashes (379) | 4-20 each, 3,792 in total | 36% of houses; jar, tin, wall safe or attic box |
| Shop stashes (89) | 4-20 each, 906 in total | 62% of shop rooms; till, top shelf or safe |
| One-of-a-kind rooms (51) | 30 each, 1,530 in total | count toward Sutherlin's completion |
| Second batch of one-offs (166) | 12-40 each, about 3,255 in total | outdoors, interactive, hard and tool finds. Generous on purpose: repairs, batteries and props are a constant drain |
| Set bonuses (5) | 50-100 each, 340 in total | gnomes, roof cats, painted rocks, balloons, weathervanes |

## Back-country finds (features/wilds)

Added December 2026. All one-time, saved in `inventory["wilds"]`.

| Source | Crystals | Notes |
|---|---|---|
| Finds (212) | 8-25 each, hard ones up to 40: 3,096 in total | home valley 41, canyon country 78, Coast Range 93 |
| Set bonuses (4) | 120-200 each, 645 in total | Umpqua-Shave boards, trail registers, hot springs, Ranger Dale's signs |
