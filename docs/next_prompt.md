# az-cloud-ws — Continuation Brief

## Current State

All three VMs are `TERMINATED` and cloud compute is stopped. `az-cloud-ws-probe-hermes-east1c` (last IP `34.139.188.6`) was created from the original Hermes disk after `advice.capacity` recommended that zone. The `us-west1-b` VM creation failed with a stockout.

Resources remaining:
- Original `az-cloud-ws-probe-hermes` and `az-cloud-ws-probe-evdi-d13` disks in `us-central1-a`.
- `az-cloud-ws-probe-hermes-east1c` disk in `us-east1-c`.
- Unused `az-cloud-ws-probe-hermes-west1b` disk in `us-west1-b`.
- Global snapshot `az-cloud-ws-probe-hermes-west1b-seed`.

Estimated disk cost is **$54.40/month**, plus snapshot storage. Deleting auxiliary resources requires owner approval. No production Terraform, PowerShell module, cloud-init scripts, or Pester tests exist yet.

## Verified Partial Result

- Moonlight paired after enabling Direct Internet access in Hermes Device Management.
- One system-managed Hermes instance owns TCP listeners 47984, 47989, 47990, and 48010. The duplicate user-level service is disabled.
- Hermes-KMS creates a 3840×2160@60 virtual display with HDR and wide color gamut.
- An initial 3840×2160@60 HEVC Main10 SDR stream worked.
- A later virtual-display stream negotiated 3840×2160@60 HEVC 10-bit HDR with Rec.2020 + SMPTE ST 2084 PQ and showed a KDE desktop with its panel and windows.
- Client measurements showed about 43 ms network latency and 0% drops. Verified logs contain no DMA-BUF/OpenGL import errors.

## Acceptance Blocker

Capture still uses **8-bit AR24 CPU copy**. The measured slow path was about **13.5 FPS** and **40 ms host processing per frame**. The official compositor package and preload are present and passed isolated pairing/GBM tests, but a sustained 60 FPS, 10-bit GPU-captured HDR desktop is not proven. Phase 0 and production implementation remain open.

## Configuration Applied on the Stopped VM

- Hermes system unit: `QT_QPA_PLATFORM=wayland`, `XDG_CURRENT_DESKTOP=KDE`, `XDG_SESSION_DESKTOP=KDE`.
- `Desktop` forces **Create a Virtual Display**. The paired device has Direct Internet permission.
- `~/.config` is owned by `nam20485`. The user-level Hermes duplicate is disabled.
- Official `hermes-kms-compositor_0.5.0-1_amd64.deb`, verified against the release `SHA256SUMS` (`ed43645f69e192606c25be0f11b003bc80a6c8c8d13534756a47037df5c0e399`).
- Official `hermes-kms-seatd_0.5.0-1_all.deb`, verified against the release `SHA256SUMS` (`1e2a03c176b940e115db318a464894cabad70a24b6781f4fb2560e13cdb7859c`).
- `~/.config/hermes-kms/kwin-session` contains `enabled`.
- `/etc/modprobe.d/hermes-kms.conf` requests `session_devices=0` for shared-host mode.
- The experimental `KWIN_DRM_DEVICES` / `KWIN_RENDER_NODES` override was removed because it broke KWin's device selection. The default KWin drop-in and compositor preload remain.

## Punktfunk Result (2026-12-25)

- Installed upstream `punktfunk-host`/`punktfunk-web` 0.49.0, `punktfunk-scripting` 0.49.0, and `punktfunk-gamescope` `3.17.0.pfhdr45-1` from the signed native apt repository. `PUNKTFUNK_GAMESTREAM=1` is set; Hermes is disabled.
- Package SHA-256 values: host `2d42ca1e078d54acbc6465dd5747c97e27eaa8a5ff1e4c74ee529dd07858ca89`, web `ee13f2b5f0175d5f557ff62ec880232d4af9dd3574793b8300414a7f508d5b11`, scripting `dda34adb1b395e9b0f3eba9dbeb72af9474903224178bb646709272acf01d458`, gamescope `da95285cf37ec641e1948f52a1a116c3c738a37a446a4d7d5cb924063cc1d3d4`.
- `vkcube (test)` passed at 3840×2160@60 with HEVC Main10 and zero-copy P010 BT.2020/PQ. The 30-second host recording measured 60.006 FPS with zero dropped/repeated frames. The 4-minute-50-second client summary measured 60.00 incoming/decode FPS, 59.96 render FPS, 0.00% network drops, 0.03% jitter loss, 73 ms average network latency, 0.59 ms decode, and 6.61 ms render.
- The KWin `Desktop` tile negotiated 8-bit SDR. Punktfunk's patched gamescope solves dedicated game HDR, not the required full HDR desktop. Capture was P010 rather than packed AR30/AB30/XR30.
- Pairing failed while Moonlight cached the old Sunshine UUID. An isolated portable profile generated a fresh identity; Moonlight supplied the PIN and `punktfunk-host ctl pin` completed the ceremony. `moonlight list` then returned both apps.

## Hermes SDR Fallback Result (2026-12-25)

- Tested 2560×2160@60 with HDR explicitly disabled. Hermes still selected **AR24 CPU-copy capture**. The 2-minute-13-second client summary showed **13.56 incoming/decode/render FPS**, 22.4 ms average host processing, 0.00% network/jitter loss, and 73 ms average network latency.
- **GPU rendering/capture is a hard requirement, and 13–18 FPS is rejected.** Reduced-resolution SDR does not make this Hermes/L4 path production-usable. Do not repeat that variant.
- All three VMs were stopped again after the test. The Hyprland 0.57.2 source/build prerequisites downloaded on the east1c VM remain only as an optional future path; its capture plugin must prove GPU capture before any client launch.

## AMD V710 / Hermes Result (2026-12-25)

- The eastus `Standard_NV12ads_V710_v5` probe paired and streamed 2560×2160@60 SDR. Required repairs included removing the cloud-image `blacklist amdgpu` entry, installing AMD firmware, setting `hermes_kms_plasma_gpu_pairing = enabled`, forcing the Desktop virtual display, and correcting the seatd unit to use `/usr/sbin/seatd`.
- Host logs confirmed `HERMES-1` with zero-copy DMA-BUF capture and `hevc_vaapi`; Moonlight used AMD hardware decode with 8-bit HEVC Main/NV12 SDR.
- The 2-minute-28-second summary showed **13.56 incoming/decode/render FPS**, 5.9 ms host processing, 0.66 ms decode, 0.00% network/jitter loss, and 68 ms average network latency. The owner observed mostly about 12 FPS with brief 30–48 FPS bursts. This fails the 60-FPS requirement, and the exact host frame-pacing cause remains unproven.
- `az-cloud-ws-probe-amd-v710` is **deallocated**. No persistent `/home` disk was created.
- A follow-up renderer-only probe passed: KWin used only connected `Virtual-1` as primary and Wayland EGL reported **AMD Radeon PRO V710**, with no software-fallback messages after a KWin restart. Required settings were `initial_enabled=1`, udev alias `/dev/amd-v710-render`, `KWIN_RENDER_NODES=/dev/amd-v710-render`, and `KWIN_DRM_DEVICES=/dev/amd-v710-render:/dev/dri/by-path/platform-hermes-kms.0-card`. Hermes was masked for the check, then unmasked and left enabled but inactive.
- The subsequent SDR stream measured **59.71 incoming/decode FPS and 59.70 render FPS** with 0.00% network loss. HEVC Main10 HDR measured **59.69 incoming/decode FPS and 59.60 render FPS**, with 0.00% network loss and 0.14% jitter loss. Live HDR overlay showed **60.36 FPS**. These results pass the production display gate.

## Approved production direction (2026-12-25)

- Implement eastus `Standard_NV12ads_V710_v5` with Ubuntu 26.04 and the validated Hermes/KWin stack.
- Persistent disks: **128 GiB Premium SSD v2 OS** ($128.12/month) and **512 GiB Premium SSD v2 `/home`** ($158.95/month), both at 22,800 IOPS / 540 MB/s.
- Local NVMe is disposable `/mnt/scratch` only. Do not put `/home`, credentials, or pairing state there. Ephemeral OS is rejected because stop-deallocate is unsupported.
- Approved specification: `docs/superpowers/specs/2026-12-25-amd-v710-production-design.md`.

## Next Agent’s Actions

1. Run `git status --short`, `git log -3 --pretty=format:'%h %s'`, and `gcloud compute instances list` to confirm current state.
2. Obtain explicit owner approval before starting any VM or creating/deleting cloud resources.
3. Select a path that can supply a **usable full desktop** with 10-bit GPU capture at sustained 60 FPS. Do not repeat the completed Punktfunk `vkcube` probe as evidence for that requirement.
4. If resuming Punktfunk, keep Hermes stopped, verify the patched gamescope and `punktfunk-host hdr-probe` before launching a client, and use an isolated Moonlight profile when the host UUID changes.
5. Record the actual capture format and client/host performance. Codec negotiation alone does not satisfy acceptance.
6. After full-desktop proof, implement Terraform, cloud-init, the PowerShell module, and Pester tests.

## Constraints

- No Flatpak or Snap anywhere.
- Use cross-platform PowerShell for operator and guest scripts.
- Pin external installers by version URL and SHA-256.
- Never put credentials in cloud-init, Terraform state, or documentation.
- Never destroy or reformat `/home`; retain `prevent_destroy = true` and `delete_on_termination = false`.
- Cloud creation, modification, deletion, startup/shutdown, and Spot eviction require explicit owner approval.
- Do not commit or push without explicit owner approval. Before any commit, remove temporary artifacts, review the diff, run `git diff --check`, and perform a secret scan.
