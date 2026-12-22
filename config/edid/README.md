# EDID Assets

## `omen-32-oled-dp-edid.bin`

- **Source**: Captured 2026-12-22 from `/sys/class/drm/card0-DP-2/edid` on the operator's local Debian 13 machine (AMD RX 6700 XT, `amdgpu` driver).
- **Monitor**: HP OMEN 32 OLED (`OMEN 32 OLED`, 3840×2160, HDR enabled locally).
- **Size / SHA-256**: 384 bytes, `0a3ee649ebf7a06ff524e7f86b5a965de9820f589092c414dad9caeff626d81b`.
- **Parsed contents (CTA-861)**:
  - HDR Static Metadata Data Block (`tag=7`, `ext_tag=6`, payload `[0x05, 0x01, 0x65, 0x4d, 0x02]` — includes ST2084 PQ support).
  - Colorimetry Data Block (`tag=7`, `ext_tag=5`).
  - Extended vendor-specific block with OUI bytes `1a 00 00` (AMD/DisplayID-related block read over DP).
  - Preferred timing `3840x2160@60`; full mode list includes `3840x2160@120`, `2560x1440@120`-class high-refresh modes (see `kscreen-doctor -o` locally).

### Known limitation for headless HDR

This EDID was read over **DisplayPort**, so it does **not** contain the **HDMI Forum Vendor-Specific Data Block** (`OUI = c4 5d 37`, `tag=3`). The headless NVIDIA + Plasma Wayland HDR recipe (documented in `docs/01-design.md` §6) requires:

1. A **forced HDMI connector** (`HDMI-A-1` — DisplayPort connectors reject HDR enable on the tested NVIDIA driver), and
2. A **real monitor EDID containing HDR Static Metadata, HDMI Forum VSDB, and BT.2020 Colorimetry blocks**.

Therefore Phase 0 also captures the OMEN 32 EDID **over an HDMI cable** (`config/edid/omen-32-oled-hdmi-edid.bin`, gitignored via `config/edid/.gitignore` so unit-specific EDIDs stay local by default; remove that one-line ignore if you intentionally want to track it in a private repo). See `docs/04-setup-guide.md` §3 for exact capture and validation steps. Do not synthesize or hand-craft EDID blocks from scratch — the tested driver rejected synthetic hand-built EDIDs for HDR even on HDMI connectors.
