# Roll A Username minigames

Autoplayer for the arcade minigames **Signal Lost** (a Chrome Dino style runner) and
**Bamboo Breeze** (a Flappy Bird style flyer) in
[Roll A Username](https://www.roblox.com/games/92988546226876) (place 92988546226876).

## Load

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/bubothy/roll-a-username-script/main/load.lua?t=" .. tostring(os.time())))()
```

## How it plays

1. Open the minigame in the game.
2. Open the menu with Right Shift, go to its tab, press **Play**.
3. The script reads the screen for about 1 second. It finds the player sprite, the
   moving obstacles, and the floor line.
4. Signal Lost: it jumps when the next obstacle gets close. The jump point follows the
   speed of the game, so it also works later in the run.
5. Bamboo Breeze: it flaps when the bird drops below a low line.

If the game listens to clicks instead of a key, press **Press: Space** to change it to
**Press: Click**. **Test jump** sends one press, to check which one works.

If it picks the wrong sprite, press **Read the screen again** while the game runs.
**Copy dump** copies every sprite, its screen place, and all remotes, for tuning.

Right Shift shows or hides the menu.
