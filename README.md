# Explosive Wall Damage (Project Zomboid Build 42)

In vanilla Build 42 a pipe bomb kills zombies and starts fires, but the wall it sits against does not even crack. With this mod, explosions break walls, doors, windows and barricades by material, so a bomb can open a way in where you would otherwise swing a sledgehammer.

![preview](preview.png)

## What it does

- **Walls:** damage falls off with distance from the blast. A wall behind another wall is shielded. Damage adds up, so a wall that held one bomb goes down to the next.
- **Doors and windows:** doors lose their own health and break, glass shatters.
- **Player-built walls and doors:** they lose their own health like any other hit.
- **Barricades:** the barricade on the blast side absorbs damage first, plank by plank. The far side only takes what got through.
- Every vanilla explosive counts: thrown or placed pipe bombs, remote, timer and sensor bombs.
- Broken walls are removed the way the sledgehammer removes them.
- Furniture, floors and stairs are never damaged. No sandbox options.

## How strong

Damage = power x 11.2 x (1 - distance / range)^2. A pipe bomb deals about 1,000 at contact, 740 one tile away, 510 two tiles away.

| Material | Health | Pipe bombs at contact |
|---|---|---|
| Glass | 50 | 1 |
| Wood | 500 | 1 |
| Plaster | 600 | 1 |
| Solid wood | 800 | 1 |
| Brick, cinder block | 2,000 | 2 |
| Metal | 2,500 | 3 |
| Stone, concrete | 3,000 | 3 |
| Door: wooden / solid / secure | 500 / 800 / 2,000 | 1 / 1 / 2 |
| Barricade: each plank / metal | 1,000 / 5,000 | 1 per plank / 5 |

Walls without a material use 600 indoors and 2,000 outdoors.

## Works well with

- [Fuel Explosions](https://steamcommunity.com/sharedfiles/filedetails/?id=3848966544): cars, gas pumps and fuel cans that explode in fire break walls too.
- [Structural Collapse](https://steamcommunity.com/sharedfiles/filedetails/?id=3837209498): blow out the ground floor walls and the floors above come down.

## Install

- Steam Workshop: https://steamcommunity.com/sharedfiles/filedetails/?id=3848966457
- Manual: copy `Contents/mods/ExplosiveWallDamage` into `%USERPROFILE%\Zomboid\mods\`.

## Compatibility

- Lua only, no vanilla files replaced.
- Multiplayer: the server works out the damage. Install it on the server; clients get it from the server's mod list.
- Safe to add to or remove from an existing save.
- Tested with in-game test scripts in single player and on a local dedicated server (Build 42.22.2).

## Support

If this mod helps you, you can support it via [Ko-fi](https://ko-fi.com/talkinghands2285) or [PayPal](https://www.paypal.com/paypalme/TalkingHands619/3). It's optional; every feature stays free.

[![ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/talkinghands2285)
