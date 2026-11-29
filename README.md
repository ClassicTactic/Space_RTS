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
4. Press Play. The output shows `Seed War server ... started` and the screen shows "Seed War: milestone 1".

## Checks

```sh
lune run tests/run          # rules tests
stylua --check src tests    # formatting
selene src                  # lint
rojo build -o build/SeedWar.rbxl
```

GitHub Actions runs all four on every pull request.

## Milestones

1. **Setup and rules** (this): tooling, every GDD number in `Config`, formulas, timers, the battle
   simulator and the economy in `Rules`, with tests.
2. Map and movement
3. Fleets and fighting
4. Saving, economy and new players: first playable version on phones
5. Shared galaxy across servers
6. Social and guilds
7. Store and launch prep
