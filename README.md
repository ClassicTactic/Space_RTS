# Seed War (Roblox)

A persistent space strategy game for Roblox, ported from the Godot prototype v7.
Design: the Seed War GDD, the Roblox design doc, the menu flowchart, the map design and the build plan
(links in the project).

## Where things live

```text
src/shared/Config/   every tuning number from the GDD (ships, layers, costs, loot, map)
src/shared/Rules/    pure formulas: levels and costs, timers, formations, battle simulator, economy
src/shared/Types.luau
src/server/          server start-up and one module per game system
src/client/          phone start-up and controllers
tests/               rules tests, run with Lune outside Roblox
```

The server owns every rule. `shared/Rules` is pure code so it can be unit-tested and used for previews
on the phone, but only the server's result counts.

## Getting started

1. Install [Aftman](https://github.com/LPGhatguy/aftman), then run `aftman install` in this folder.
   That installs the pinned Rojo, Selene, StyLua and Lune versions from `aftman.toml`.
2. In Roblox Studio, install the Rojo plugin and open your test place.
3. Run `rojo serve` here and press Connect in the Rojo plugin. The code syncs into Studio live.
4. Press Play. The map loads around your home planet and the tutorial starts.

In Studio the game runs on its own: saves stay in memory unless Studio has API access (Game
Settings > Security > Enable Studio Access to API Services), text isn't filtered, and the
shared galaxy, guild updates across servers and notifications are off. The **Test** button
(Studio, or places with the workspace attribute `TestPlace = true`) gives resources, finishes
timers, skips time and starts a bot load test.

## Play-testing in a published place

1. Publish the place to a private test experience (File > Publish to Roblox As...).
2. Game Settings > Security: turn on **Enable Studio Access to API Services**.
3. On the workspace, set the attribute `TestPlace = true` and `Testers = "123,456"` (user ids
   who get the test tools). Set `Admins = "123"` for people who answer support tickets.
4. Test with several servers: Studio's Test > Clients and Servers runs one server, so for the
   shared galaxy start two live servers (join with two accounts while the first server is full,
   or set Max Players to 1 for the test). Both should show the same fleets and planets.
5. Load test: press Test > "Load test: 200 bot fleets" and watch the server output for
   `[LoadTest]` lines (fleets moving, FPS, memory and traffic every 10 seconds).

## Before launch

- **Store**: create a Developer Product for each item in `src/shared/Config/Store.luau`
  (Creator Dashboard > Monetization > Developer Products), set its price, and paste its id into
  `productId`. Items left at 0 stay hidden. The prices in the file are placeholders.
- **Notifications**: create notification strings in the Creator Dashboard (Engagement >
  Notifications) and paste their ids into `Notify.TEMPLATES` in
  `src/server/Systems/Notify.luau`. Create an Open Cloud API key with permission to send user
  notifications for this experience and add it as an experience secret named
  `OpenCloudNotifications` (Game Settings > Security > Secrets).
- **Closed test**: keep the experience private, add testers through a group or friends, and
  leave `TestPlace` off on the live place so the test tools never appear.
- **Balancing**: `lune run tools/balance` prints upgrade costs, build times and how many hours
  of income each costs. Tuning numbers all live in `src/shared/Config`.
- Fill in the experience questionnaire (Maturity & Compliance) and the privacy settings.

## Checks

```sh
lune run tests/run          # rules tests
stylua --check src tests    # formatting
selene src                  # lint
rojo build -o build/SeedWar.rbxl
```

GitHub Actions runs all four on every pull request.

## Milestones

1. **Setup and rules**: tooling, every GDD number in `Config`, formulas, timers, the battle
   simulator and the economy in `Rules`, with tests.
2. **Map and movement**: the galaxy from a seed, chunked map on the phone, A* paths, folding,
   the heat map.
3. **Fleets and fighting**: crafting, upgrades, formations, battles, raiders, moons and planet
   capture.
4. **Saving, economy and new players**: DataStore saves with session locks, income and upkeep,
   the tutorial and test tools.
5. **Shared galaxy**: galaxy directory, server routing, live map state shared through
   MemoryStores and MessagingService, battle locks, cross-server PvP, bot load test.
6. **Social and guilds**: transmissions, profiles, friends and blocks, guilds with chat, ranks,
   marks, resource transport and guild planets.
7. **Store and launch prep**: Robux store, daily loyalty rewards, push notifications, support
   tickets and account deletion, balancing report.
