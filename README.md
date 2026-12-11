# Roll A Username minigames

Helper for the arcade minigames **Signal Lost** and **Bamboo Breeze** in
[Roll A Username](https://www.roblox.com/games/92988546226876) (place 92988546226876).

## Load

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/bubothy/roll-a-username-script/main/load.lua?t=" .. tostring(os.time())))()
```

## What it does

- Logs every remote the game fires, with arguments.
- **Learn** records the traffic your client sends while you win a minigame.
- **Save win** stores that traffic in `rau_minigames.json`.
- **Replay** sends the same traffic again. A saved win also fires by itself when
  the minigame opens.
- **Auto click** clicks visible minigame buttons.
- **Dump** copies the PlayerGui tree and the remote list, so the script can be tuned.

Right Shift shows or hides the menu.
