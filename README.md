# ICEDRAGON HUB

Multi-game Roblox hub (`tumbalakbseu2-oss/ICEDRAGON-HUB`) with an open Frost Key UI loader (`loader.lua`) and homemade-obfuscated payloads served directly from VampAuth.

## Universal Loader

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/tumbalakbseu2-oss/ICEDRAGON-HUB/main/loader.lua?t=" .. os.time()))()
```

- Get Key: `https://vampauth.com/JUHQH1GGWXPPS4UU/flow`
- Saved keys are cached locally in `icedragon_hub_key.txt` (run `_G.ICEDRAGON_RESET_KEY()` to reset).

## Supported Games

| Game | PlaceId | GameId (Universe) | Delivery |
| --- | --- | --- | --- |
| Dragon Arena | `83694443310872` | `10771238997` | VampAuth Hosted Loader |
| Do Not Stop | `116779912472448` (+ sub-places) | `10772946647` | VampAuth Hosted Loader |
| Symphony Orchestra Simulator | `120009540834199` | `10772237634` | VampAuth Hosted Loader |
| Steal an Anime Pack | `133151378618377` | `10701622575` | VampAuth Hosted Loader |
