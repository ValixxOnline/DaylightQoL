# Daylight QoL

Separate width and height for Daylight UI's buff bars and unit-frame auras.

![Daylight QoL](Screenshots/banner.png)

Daylight keeps one size and derives the other from a fixed aspect. Each row here can take over with its own width and height. Off, Daylight's own size slider stays in charge.

![Settings](Screenshots/settings.png)

## Requirements

- [Daylight UI](https://www.curseforge.com/wow/addons/daylightui)
- Optional: Daylight UI Buffs, for the buff and debuff bars
- Optional: Daylight UI Unit Frames, for player, target, focus, pet, party, and raid auras

WoW: Forever, interface `16001`, `16002`.

## Install

1. Install Daylight UI.
2. Copy the `DaylightQoL` folder into `Interface/AddOns`.
3. Enable **Daylight QoL** at the character select screen.
4. `/reload`.

`/dui` opens Daylight UI's options. **Daylight QoL** is its own section under Plugins, and **Buffs** is a page in it. On API 1.29 those pages sit under **Valixx's**.

## Sizes

Turn a row on to set that icon's width and height. The sliders start from the size already on screen.

| Row | What it sizes |
| --- | --- |
| Buff bar | Buff icons beside the info panel. |
| Debuff bar | Debuff icons under that bar. |
| Player | Buffs and debuffs on the player frame. The personal resource display follows this too. |
| Target | Buffs and debuffs on the target frame. |
| Focus | Buffs and debuffs on the focus frame. |
| Pet | Buffs and debuffs on the pet frame. |
| Party | Buffs, debuffs, and crowd control on party frames. |
| Raid | Buffs, debuffs, and crowd control on raid frames. |

Nameplate auras are not covered.

## Slash

`/valixx` opens the welcome window: which of these plugins are installed, their versions, settings, and links. `/valixx news` opens What's new.

## Power bar border

Daylight draws a line between the health and the power bar and gives that line no setting. Border thickness at 0 does not clear it. **Frames › Hide power bar border** removes the line. A power line under the frame, and a power bar moved out on its own, lose their outline too. The frame's own border stays.
