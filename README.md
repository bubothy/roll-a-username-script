# Roll A Username minigames

Autoplayer for the arcade minigames **Signal Lost** (Dino style runner) and
**Bamboo Breeze** (Flappy Bird style flyer) in
[Roll A Username](https://www.roblox.com/games/92988546226876) (place 92988546226876).

## Load

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/bubothy/roll-a-username-script/main/load.lua?t=" .. tostring(os.time())))()
```

## How to use

1. Open one minigame and start it.
2. Open the menu with Right Shift, pick the tab for that minigame, press Play.
3. The script reads the play board for about one second, then plays.

## Buttons

- **Play / Stop**: start or stop the autoplay.
- **Test press**: sends one Space press (or one click).
- **Set player**: then click the player sprite in the game. Use this if the script
  picks the wrong sprite.
- **Read again**: reads the play board again.
- **Press: Space / Click**: chooses how the script presses.
- **- / +**: makes the jump come later or earlier, in steps of 10 ms. For the bird
  it makes the flap height lower or higher.
- **Copy dump**: copies the sprite list and the remote list. Send that text to Buffy.

## What the script does

- Finds the biggest box inside the minigame window: that is the play board.
- Finds the player sprite: the one that stays on the left and does not move sideways.
- Signal Lost: jumps when the next obstacle is close, and does not jump in the air.
- Bamboo Breeze: finds the next pair of pipes and aims at the middle of the gap.
- Presses Space to restart when the game stops moving.
