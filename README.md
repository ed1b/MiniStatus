# MiniStatus

A lightweight Elder Scrolls Online (ESO) HUD add-on that displays a compact, movable status bar with your character's gear, consumables, and inventory status at a glance.

![MiniStatus HUD](MiniStatus_SS.jpg)

## Features

The HUD bar displays widgets left-to-right and automatically hides empty/uncharged weapon slots while resizing the panel without gaps:

1. **Armor Durability** — Average condition percentage across all equipped armor and shields.
2. **Weapon Charges (Both Bars)** — Charge percentage and item icons for:
   - Primary Main Hand & Off Hand
   - Backup Main Hand & Off Hand
3. **Lockpicks** — Total lockpick count in your backpack (normal and stolen combined).
4. **Soul Gems** — Filled and empty soul gem counts (`filled/empty`) for your character's effective level, with a dynamic icon.
5. **Backpack Space** — Free and total backpack slots (`free/total`).

### Color-Coded Thresholds

Status values are color-coded for quick reading:
- **Green**: `> 20`
- **Yellow**: `11 – 20`
- **Red**: `≤ 10`

### Movable HUD

The bar starts anchored to the bottom-left of the screen and can be dragged to any position (clamped to screen bounds).

## Installation

1. Download or copy the `MiniStatus` folder into your ESO `AddOns` directory:
   - **Windows**: `C:\Users\<YourUser>\Documents\Elder Scrolls Online\live\AddOns\`
2. Verify the folder is named `MiniStatus` and contains:
   - `MiniStatus.lua`
   - `MiniStatus.txt`
3. Launch Elder Scrolls Online, open the **AddOns** menu, and enable **MiniStatus**.

## Slash Commands

- `/ministatus` — Outputs weapon charge diagnostics for all four weapon slots and soul gem details to chat.

## Info

- **Author**: Al Faqir
- **Version**: 1.0
- **API Version**: 101036
