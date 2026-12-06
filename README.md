# Weapon Swapper - Monster Hunter Wilds

![REFramework](https://img.shields.io/badge/REFramework-Required-red)

A REFramework mod for Monster Hunter Wilds that lets you swap weapons with a hotkey. Swap to your reserve weapon, or set up hotkeys for weapons in your equipment box, without needing your Seikret or a tent.

## Demo

[![Weapon Swapper Demo](https://img.youtube.com/vi/aUiELxYkInI/0.jpg)](https://youtu.be/aUiELxYkInI)

## Features

- Swap between your main and reserve weapon with a hotkey
- Equip any weapon from your equipment box with its own hotkey
- Hotkeys work with keyboard or controller, including key combinations
- If your weapon is drawn when you swap, the new weapon gets drawn too
- Optional setting to skip the weapon ready animation
- Swapping is blocked in combat by default, but you can turn that off

## Installation

1. Install [REFramework](https://www.nexusmods.com/monsterhunterwilds/mods/93)
2. Extract the zip into your Monster Hunter Wilds folder
3. Launch the game and open the **Script Generated UI** tab in the REFramework menu

## Usage

Click **Toggle Weapon Swapper GUI** under **Script Generated UI** to open the Weapon Swapper window. The window stays open until you close it, and it only shows while the REFramework menu is open.

**Reserve weapon**
- Click **Change Keybind** on the Reserve weapon row and press the key or button combination you want to use.
- Press it in game to swap your main and reserve weapon. Pressing it again before the swap finishes cancels it.

**Box weapons**
- Pick a weapon from the dropdown and click **Add**. The list fills in when you open the menu. Use **Refresh** if you've changed your box since then.
- Click **Change Keybind** on its row to give it a hotkey.
- Pressing the hotkey makes that weapon your main weapon. If it's already your reserve weapon, it does a normal reserve swap instead.
- Click **Remove** to take a weapon off the list.

**Settings** (in the window's Settings menu)
- **Allow in combat** - Allow swapping during combat.
- **Skip weapon ready animation** - Go straight to the ready stance instead of playing the draw animation.

## Notes

- Equipping a box weapon reloads your hunter, the same way changing equipment at the box does, so you'll see a short reload.
- Box weapons are saved by their spot in your equipment box. If you move or sell one, its hotkey will stop working. Remove it and add it again.
- Swapping is blocked while a facility menu is open or while you're in a tent.

## Credits

Made by **Bimmr** using **REFramework**.

## Links

- [Nexus Mods page](https://www.nexusmods.com/monsterhunterwilds/mods/1167)
- [GitHub](https://github.com/Bimmr/MHWS-Weapon-Swapper)
