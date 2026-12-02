# MooreOS NOTES

Running log of decisions and open items. Newest first.

<!-- MEMORY_UPDATE_START -->
### Update: 2026-12-02
* **Decisions/Changes**: Added `ghost` module (off by default): `ghost on/off/status/mac` flips a random MAC on all wifi/ethernet connections, stops sending the hostname over DHCP, and uses IPv6 privacy addressing, all via nmcli (no sudo). 👻 shows in the status bar (`ghost is-on`). `scanRandMacAddress` on by default (safe). Pairs with `beef share` (Funnel) to hide BeEF hosting from the LAN. Also added `nmap` to the `beef` module.
* **Known Bugs/Gaps**: Random MAC can trip captive portals / MAC-whitelisted networks, so ghost is a toggle, not a default. A network joined while ghosted needs `ghost on` re-run so the new profile gets a random MAC. Untested on hardware: MAC actually changes on reconnect, and the status-bar glyph.
<!-- MEMORY_UPDATE_END -->
