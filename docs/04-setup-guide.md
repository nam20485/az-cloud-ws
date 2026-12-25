# 04 — Operator Setup and Usage Guide

This guide has two clearly separated parts:

- **Part A — Available today (no project code needed):** setting up your local Debian 13 client, capturing the HDMI EDID, installing Azure CLI, checking credits/Spot quotas, and understanding Phase 0.
- **Part B — Commands after implementation:** the `ws.ps1` / Terraform workflow that will exist **after** the development plan (`03-development-plan.md`) is implemented. Those scripts do **not** exist yet — do not run `ws.ps1` commands before Phase 2 is built.

Primary design references: [`01-design.md`](01-design.md), [`02-architecture-guide.md`](02-architecture-guide.md), [`03-development-plan.md`](03-development-plan.md).

---

# Part A — Operator Preparation (Can Be Done Now)

## 1. Local Client Setup on Debian 13 (RX 6700 XT + OMEN 32 OLED)

Your machine already has:
- Debian 13 KDE Plasma **Wayland**, `kscreen-doctor`, `kwin_wayland`.
- RX 6700 XT (`1002:73df`, `/dev/dri/renderD128`) with Mesa VA-API and Vulkan drivers (`mesa-va-drivers` 25.0.7, `mesa-vulkan-drivers` 25.0.7). **Project hard rule: never install or use Flatpak or Snap.**
- Both OMEN 32 OLED monitors (`DP-2` and `DP-3`) reporting `HDR: enabled` at 3840×2160.
- A secondary **NVIDIA Quadro P400** (`10de:1cb3`) — which is why we pin decode to AMD below so Moonlight doesn't initialize VAAPI on the NVIDIA card.

### 1.1 Install Moonlight Qt 6.2.0 (Native Source Build — No Flatpak or Snap)

**Installed and verified 2026-12-24:** the binary is at `~/.local/lib/moonlight-qt/moonlight`, with executable PowerShell launcher `~/.local/bin/moonlight`. Build dependencies are in `~/.local/opt/moonlight-deps`; the launcher also selects Mesa **26.1.6** from `~/.local/opt/mesa-hdr` (`trixie-backports`) because system Mesa **25.0.7** rejects HDR10 Vulkan surfaces. Runtime logs verify `libqwayland-generic.so`, AMD VAAPI accelerated rendering on Wayland, and successful Vulkan HDR10 capability selection. The build below remains the reproducible reference for a normal host-native `apt` setup.

**Why a source build:** Flatpak and Snap are prohibited. `moonlight-qt` is not in Debian trixie's apt repositories, and the official `v6.2.0` AppImage was downloaded and extracted to inspect (SHA-256 `787b0dcbd42ae90620e76fb8d77d7c441ba6473a91c2d7fc3a0fc2466f992437`, `54,032,888` bytes) — its `usr/plugins/platforms/` contains **only `libqxcb.so`** (X11/XWayland), with no `libqwayland` plugin or `libQt6WaylandClient`. Running it on XWayland would break the native Wayland HDR pipeline. Building pinned source against Debian 13's system Qt 6 (`6.8.2`) gives native Wayland + VAAPI HDR on RX 6700 XT.

All package names and versions below were verified in local apt metadata on this Debian 13 machine. (Upstream's README lists `libqt6svg6-dev`, which is not a Debian package — Debian's name is `qt6-svg-dev`.)

1. Install build and Qt 6 Wayland runtime dependencies:

```bash
sudo apt install -y \
  build-essential git pkg-config qmake6 cmake \
  qt6-base-dev qt6-base-dev-tools qt6-declarative-dev qt6-svg-dev qt6-wayland qt6-shadertools-dev \
  qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-templates \
  qml6-module-qtquick-layouts qml6-module-qtqml-workerscript qml6-module-qtquick-window \
  libegl1-mesa-dev libgl1-mesa-dev libdrm-dev wayland-protocols libxkbcommon-dev \
  libopus-dev libsdl2-dev libsdl2-ttf-dev libssl-dev \
  libavcodec-dev libavformat-dev libavutil-dev libswscale-dev \
  libva-dev libvdpau-dev libplacebo-dev
```

2. Clone and checkout pinned commit (`v6.2.0`), then build:

```bash
SRC_DIR="$HOME/.local/src/moonlight-qt"
if [ ! -d "$SRC_DIR/.git" ]; then
  git clone https://github.com/moonlight-stream/moonlight-qt.git "$SRC_DIR"
fi
cd "$SRC_DIR"
git checkout de2467e433821664cdd2224aad8c89a625be1ad9
test "$(git rev-parse HEAD)" = "de2467e433821664cdd2224aad8c89a625be1ad9" || { echo "Commit mismatch — aborting"; exit 1; }
git submodule update --init --recursive
qmake6 moonlight-qt.pro "CONFIG+=release"
make -j"$(nproc)" release
test -x app/moonlight
```

3. Install binary to `~/.local/bin/moonlight` (already on `PATH`, no sudo needed):

```bash
mkdir -p "$HOME/.local/bin"
install -m 0755 "$HOME/.local/src/moonlight-qt/app/moonlight" "$HOME/.local/bin/moonlight"
command -v moonlight
```

Launch with the installed PowerShell wrapper, which sets `QT_QPA_PLATFORM=wayland` (strict, no `;xcb` fallback), `LIBVA_DRIVER_NAME=radeonsi`, `MESA_VK_DEVICE_SELECT=1002:73df`, the user-local library path, and the Mesa 26.1.6 RADV ICD:

```bash
QT_DEBUG_PLUGINS=1 moonlight 2>&1 | grep -m 3 -i 'wayland'
```

Expected: Qt plugin loader lines showing the host `/usr/lib/x86_64-linux-gnu/qt6/plugins/platforms/libqwayland.so` loaded (and **not** `libqxcb.so`). Close Moonlight normally after checking (its config lives directly in `~/.config/Moonlight Game Streaming Project/`). Phase 0's `Connect-Moonlight.ps1` helper wraps this exact launch environment.

### 1.2 (Optional but recommended) Verify HEVC Main10 decode with `vainfo`

`vainfo` **2.22.0** is now installed user-locally at `~/.local/bin/vainfo`. Query the RX 6700 XT DRM render node directly:

```bash
sudo apt install -y vainfo
LIBVA_DRIVER_NAME=radeonsi ~/.local/bin/vainfo --display drm --device /dev/dri/renderD128 | grep -E 'Driver version|VAProfileHEVCMain'
```

Look for:
- `VAProfileHEVCMain : VAEntrypointVLD`
- `VAProfileHEVCMain10 : VAEntrypointVLD`

(`VAEntrypointVLD` = hardware decode. `EncSlice` is encode — Moonlight client only needs `VLD` decode on your RX 6700 XT; encoding happens on the remote A10.)

### 1.3 Verify local HDR before streaming

Moonlight on KDE Wayland does not reliably auto-enable local monitor HDR when a stream starts (known client behavior, `moonlight-qt#1577`). Check before connecting:

```bash
kscreen-doctor -o | grep -E 'Output:|HDR:|Wide Color Gamut:|Modes:'
```

Both `DP-2` and `DP-3` already show `HDR: enabled`. To enable on a specific output manually (syntax verified on your installed `kscreen-doctor`):

```bash
kscreen-doctor output.DP-2.hdr.enable output.DP-2.wcg.enable
```

Note: your local monitors run 3840×2160@240 HDR — that is fine for displaying a 3840×2160@60 or 2560×1440@60/120 stream. On a 32" 4K monitor at 1.5 scale, a fullscreen 4K stream gives pixel-exact 1:1 pixels without client scaling (official Moonlight docs warn that scaling artifacts are most visible when stream resolution differs from host display resolution — keep **Moonlight stream resolution == host desktop mode**, which this design enforces).

## 2. Launch Moonlight Client Settings Reference

Launch from a terminal with the installed PowerShell wrapper, which applies native Wayland, AMD decode, and HDR-capable Mesa settings:

```bash
moonlight
```

Inside Moonlight **Settings** (gear icon), set:

| Setting | Recommended value | Notes |
|---|---|---|
| Resolution | Custom: **3840 × 2160** | Primary default (subject to Phase-0 host EDID check); `2560 × 1440` if testing high-refresh profile |
| FPS | **60** | Default headless NVIDIA cap is 60 Hz. Choose `120` only if Phase-0 1440p120 profile passed |
| Video codec | **HEVC (H.265)** | Must be HEVC — do not leave on H.264 (8-bit only); do not use AV1 (A10 has no AV1 encoder) |
| HDR | **Enabled** (check the HDR option in video settings) | Only grayed out if client Wayland/VAAPI capability probe failed |
| Bitrate | **40–60 Mbps** initially; raise to 80–100 Mbps if needed | Higher bitrate looks better on text/HDR but directly increases Azure internet **egress GB charges** ($0.08/GB after first 100 GB/mo on Internet routing) |
| Optimize mouse for remote desktop instead of games | Enable if desktop cursor feels off | Toggleable in-stream with `Ctrl+Alt+Shift+L` |
| Frame pacing / VSync | Default (leave off frame pacing initially) | Adjust only if Moonlight stats show pacing jitter |

Useful Moonlight PC shortcuts (official Moonlight docs):

| Shortcut | Action |
|---|---|
| `Ctrl+Alt+Shift+Q` | **Quit stream session** (use this — minimizing window keeps host encoding & sending egress!) |
| `Ctrl+Alt+Shift+S` | Toggle **performance stats overlay** (check codec, fps, network RTT, decode time, dropped frames) |
| `Ctrl+Alt+Shift+X` | Toggle fullscreen / windowed |
| `Ctrl+Alt+Shift+Z` | Toggle keyboard & mouse capture (lets you use local machine while stream stays connected) |
| `Ctrl+Alt+Shift+V` | Send clipboard text to host |
| `Ctrl+Alt+Shift+L` | Toggle locking mouse pointer to video area |

## 3. Capture the OMEN 32 EDID Over HDMI (Required for True HDR10 Probe)

Why: the EDID currently readable on your machine came over DisplayPort and lacks the **HDMI Forum Vendor-Specific Data Block (`OUI c4 5d 37`)**. The proven headless NVIDIA HDR path needs an **HDMI connector** with a **real monitor EDID** carrying HDR Static Metadata + HDMI Forum VSDB. I already saved the DP EDID for reference at `config/edid/omen-32-oled-dp-edid.bin` (384 B, SHA-256 `0a3ee649…d81b`).

Steps (takes ~2 minutes):
1. Connect one **spare HDMI cable** from your RX 6700 XT's **HDMI output** (`HDMI-A-1` port on that GPU) to an **HDMI input on one OMEN 32 monitor**. You can leave your two DP cables plugged in too — just note the new HDMI output will become a third active display until we read it. (If the KVM/dock blocks EDID, connect directly GPU-to-monitor.)
2. On Debian 13, find which `/sys/class/drm/card*-*HDMI*` connector is now `connected` and has non-zero EDID:

```bash
for d in /sys/class/drm/*-HDMI-*; do
  [ -f "$d/status" ] || continue
  printf '%s status=%s edid_bytes=%s\n' "$d" "$(cat "$d/status")" "$(wc -c < "$d/edid")"
done
```

3. Copy that connector's EDID to the project and compute its SHA-256 (replace `<CONN>` with e.g. `card0-HDMI-A-1` — note if card numbering changed after hotplug, use the one reporting `status=connected` with non-zero EDID):

```bash
EDID_DIR="$HOME/src/github/nam20485/az-cloud-ws/config/edid"
CONN="card0-HDMI-A-1"   # adjust if step 2 reported a different connected HDMI path
sudo cp "/sys/class/drm/$CONN/edid" "$EDID_DIR/omen-32-oled-hdmi-edid.bin"
sudo chown "$USER:$USER" "$EDID_DIR/omen-32-oled-hdmi-edid.bin"
wc -c "$EDID_DIR/omen-32-oled-hdmi-edid.bin"
sha256sum "$EDID_DIR/omen-32-oled-hdmi-edid.bin"
```

4. Verify it contains the three required CTA-861 blocks and valid checksums (read-only Python check — `python3` is preinstalled on your machine):

```bash
python3 - "$HOME/src/github/nam20485/az-cloud-ws/config/edid/omen-32-oled-hdmi-edid.bin" <<'PY'
import sys
b = open(sys.argv[1], 'rb').read()
assert len(b) >= 256 and len(b) % 128 == 0, f"Unexpected EDID length {len(b)}"
for blk in range(len(b)//128):
    chunk = b[blk*128:(blk+1)*128]
    assert sum(chunk) % 256 == 0, f"Checksum failed on EDID block {blk}"
assert b[126] >= 1 and b[128] == 0x02, "Missing CTA-861 extension"
cta = b[128:256]
off = cta[2]
found_vsdb = False
found_hdr = False
found_col = False
idx = 4
while idx < off and cta[idx] != 0:
    tag = cta[idx] >> 5
    ln = cta[idx] & 0x1f
    body = cta[idx+1:idx+1+ln]
    if tag == 3 and len(body) >= 3 and body[:3].hex() == 'c45d37':
        found_vsdb = True
        print("HDMI Forum VSDB found, raw:", body.hex())
    if tag == 7 and body:
        if body[0] == 0x06:
            found_hdr = True
            print("HDR Static Metadata block:", body.hex())
        if body[0] == 0x05:
            found_col = True
            print("Colorimetry block:", body.hex())
    idx += 1 + ln
print(f"RESULT: hdmi_forum_vsdb={found_vsdb} hdr_static_metadata={found_hdr} colorimetry={found_col}")
assert found_vsdb and found_hdr and found_col, "EDID is missing a required block — check HDMI cable/port or try monitor's other HDMI port"
PY
```

`RESULT` must print `hdmi_forum_vsdb=True hdr_static_metadata=True colorimetry=True`. (This `config/edid/.gitignore` already excludes `omen-32-oled-hdmi-edid.bin` by default so unit-specific EDID files aren't pushed accidentally — remove that ignore line if you prefer to commit it to a private repo.)

After reading the EDID, you can unplug the extra HDMI cable or disable that extra output with `kscreen-doctor output.<HDMI-connector>.disable`.

## 4. Install Azure CLI on Debian 13 and Log In

Your machine has `pwsh`, `terraform`, and Azure CLI **2.94.1** installed user-locally at `~/bin/az`. The CLI still needs interactive login. Microsoft's wrapper at `aka.ms/InstallAzureCli` currently downloads `virtualenv` **16.7.11**, which fails on this machine's Python 3.13; the working installation uses Python's standard `venv` module and the same PyPI `azure-cli` package:

```bash
python3 -m venv --clear "$HOME/lib/azure-cli"
"$HOME/lib/azure-cli/bin/python" -m pip install azure-cli
mkdir -p "$HOME/bin"
ln -sfn "$HOME/lib/azure-cli/bin/az" "$HOME/bin/az"
```

Open a new terminal (or add `~/bin` to `PATH` for this session) and log in with device code:

```bash
export PATH="$HOME/bin:$PATH"
az --version | head -n 5
az login --use-device-code
az account list --output table
az account set --subscription "<your-subscription-name-or-id>"
az account show --output table
```

## 5. Check Subscription Offer, Credits, and GPU Spot Quotas

### 5.1 Subscription offer type (Spot compatibility)

Azure Spot VMs are documented as supported on **Pay-As-You-Go (`003P`)**, **Sponsored (`0036P` and `0136P`)**, **Enterprise Agreement**, and **CSP** offers. If your credits came from **Azure for Students**, GPU SKUs and Spot availability are commonly restricted (often 0 GPU quota). Check in **Azure Portal → Subscriptions → your subscription → Overview / Properties → Offer ID** (and check remaining credits under **Cost Management + Billing → Credits** if your subscription type shows credits there). Note on Microsoft for Startups / Sponsored credits: GPU quotas may still default to 0 and require a support/portal quota request.

### 5.2 Check family vCPU quota and Spot quota in `westus3`

**Current gate (checked 2026-12-24):** subscription policies now report `quotaId = PayAsYouGo_2014-09-01` and `spendingLimit = Off`. The `westus3` A10 family quota remains **0 vCPUs**; all three target A10 VM SKUs are listed with no SKU restrictions. Latest family request **`d7c1fe39-2d43-44d0-a86b-1c3b6daa6704`** failed with **`QuotaNotAvailableForResource`**, so GPU family access requires a support exception. The Spot quota is `lowPriorityCores` (`Total Regional Low-priority vCPUs`), currently **3 vCPUs**. Its 24-vCPU request was rate-limited with `RequestThrottled`; retry after **2026-12-24 06:17 PST**. Support ticket API operation **`7aa6e76b-eed8-46d2-84aa-ba1127c30fb3`** failed with **`InvalidSupportPlan`**: the current plan is **Free**, and API ticket creation requires a higher-tier support plan. No support ticket was created. Gate 0B remains open.

Run these read-only queries (your account's localized quota names can vary — the first query lists every quota containing `NV` so you can spot the exact family name string):

```bash
az vm list-usage --location westus3 \
  --query "[?contains(name.value,'NV') || contains(name.value,'Spot') || contains(name.localizedValue,'Spot')].{NameId:name.value, DisplayName:name.localizedValue, Current:currentValue, Limit:limit}" \
  -o table
```

- Family quota for A10 fractional VMs will mention **`NVadsA10`** in `NameId`/`DisplayName` (record the exact `name.value` for your subscription — Azure family identifiers like `Standard NVASv3 Family` are specific strings, do not guess them when requesting via API).
- Spot vCPU quota is separate: look for a quota with `Spot` in its name (e.g. `Total Regional Spot vCPUs` or `Spot Standard vCPUs`).
- Both **Spot regional vCPUs ≥ 12** and the **target family vCPU quota ≥ 12** are required to launch `Standard_NV12ads_A10_v5` (12 vCPUs).

To request increases if either limit is below 12:
1. Open **Azure Portal → Subscriptions → `<your subscription>` → Settings → Usage + quotas**.
2. Filter by Location = **West US 3** and search for `NVadsA10` (or exact family string from above) and `Spot`.
3. Click the pencil/request icon → request **12–24 vCPUs** (or 36 for `NV18ads` ladder headroom) → submit with a short business reason ("Development GPU workstation Spot VM").
4. Recheck `az vm list-usage` until limits are granted before running Phase 0 probe.

### 5.3 Protect credits with a budget alert

In **Azure Portal → Cost Management + Billing → Budgets → Add**:
- Create a monthly budget on the subscription or resource group (e.g. **$50** budget with alerts at **50%**, **80%**, **100%** emailed to you).
- This protects against forgetting a VM running 24×7 or unexpected video egress. Credits are a payment source, not a hard spending cap unless quota/budget rules are configured.

## 6. How the Probe and Deployment Will Work (Manual Equivalents for Reference)

For transparency, here are the exact underlying Azure primitives the automation wraps — **you do not need to run these by hand if you approve implementation** (Phase 0 `Invoke-CloudWorkstationProbe` automates them cleanly with teardown).

Disposable probe VM creation equivalent (for understanding only — run only if intentionally testing manually, and delete afterward):

```bash
# Values shown for reference — Phase 0 script runs the Terraform infra/probe module instead.
RG="rg-az-cloud-ws-probe-manual"
LOC="westus3"
MYIP="$(curl -4 -fsS https://api.ipify.org)/32"
echo "Client IP allowlist: $MYIP"

# Standard security type + Secure Boot / vTPM explicitly disabled (GRID driver requirement)
NSG="ws-probe-nsg"
az group create -n "$RG" -l "$LOC"
az network nsg create -g "$RG" -n "$NSG" -l "$LOC"
az vm create -g "$RG" -n ws-probe -l "$LOC" \
  --image Canonical:ubuntu-24_04-lts:server:latest \
  --size Standard_NV12ads_A10_v5 \
  --priority Spot --eviction-policy Deallocate --max-price -1 \
  --security-type Standard \
  --os-disk-size-gb 128 --storage-sku Premium_LRS \
  --public-ip-sku Standard --admin-username wsadmin \
  --ssh-key-values "$HOME/.ssh/az-cloud-ws_ed25519.pub" \
  --nsg "$NSG"

# Lock NSG to operator IP only (SSH + Moonlight ports; NEVER open 47990 externally)
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n allow-ssh-from-me --priority 100 --access Allow --protocol Tcp --direction Inbound --source-address-prefixes "$MYIP" --destination-port-ranges 22
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n allow-moonlight-tcp-from-me --priority 101 --access Allow --protocol Tcp --direction Inbound --source-address-prefixes "$MYIP" --destination-port-ranges 47984 47989 48010
az network nsg rule create -g "$RG" --nsg-name "$NSG" -n allow-moonlight-udp-from-me --priority 102 --access Allow --protocol Udp --direction Inbound --source-address-prefixes "$MYIP" --destination-port-ranges 47998 47999 48000 48002 48010

# Inspect Secure Boot state after boot (must be disabled before running GRID driver)
az ssh vm -g "$RG" -n ws-probe -- -t 'mokutil --sb-state || cat /sys/firmware/efi/efivars/SecureBoot-*'

# When finished testing — ALWAYS clean up the manual probe (destroys VM + its OS disk + NIC; no /home disk here)
az group delete -n "$RG" --yes --no-wait
```

Notes on the reference snippet:
- Pass `--security-type Standard` plus explicit disablement if ever `secureBootEnabled` reports true (`az vm deallocate` then `az vm update --set securityProfile.uefiSettings.secureBootEnabled=false securityProfile.uefiSettings.vTpmEnabled=false` then `az vm start`). Phase 0 script verifies `SecureBoot disabled` over SSH before installing GRID — never assumes.
- Probe VM uses its own throwaway RG and has **no `/home` managed disk**, so deleting the RG cannot touch real user data.

## 7. Bootstrapping Internals Reference (What Guest Scripts Do)

When cloud-init / Phase 1 bootstrap runs, it performs these exact verified steps on Ubuntu 24.04:

0. **PowerShell runtime (`pwsh`)**: downloads `https://github.com/PowerShell/PowerShell/releases/download/v7.7.1/powershell-7.7.1-linux-x64.tar.gz` (expected size `76891659` bytes, SHA-256 `a65a8c81e51dbc4d4f492c737b0a0c635444107748bfb470b04819932dde79eb`), extracts to `/opt/microsoft/powershell/7.7.1`, installs `libicu74`, and links `/usr/bin/pwsh`.

1. **Secure Boot + kernel headers**: confirms Secure Boot disabled; `apt-get install -y build-essential dkms linux-headers-$(uname -r) linux-headers-azure`.
2. **GRID driver (pinned)**:
   ```bash
   curl -fL -o /var/cache/ws/NVIDIA-Linux-x86_64-595.91.07-grid-azure.run \
     https://download.microsoft.com/download/a7cb6d36-3bbc-43d6-9e88-e0842e6f9ab9/NVIDIA-Linux-x86_64-595.91.07-grid-azure.run
   cd /var/cache/ws
   echo "72056e38ee17d86606ebdb97594d01cd1fe64b1fbd7e1a888634fa959529ca0a  NVIDIA-Linux-x86_64-595.91.07-grid-azure.run" | sha256sum -c -
   chmod +x NVIDIA-Linux-x86_64-595.91.07-grid-azure.run
   sh ./NVIDIA-Linux-x86_64-595.91.07-grid-azure.run --silent --dkms
   ```
3. **KDE Plasma 6 Wayland**: installs `kde-plasma-desktop sddm kwin-wayland kscreen kde-cli-tools konsole`; SDDM drop-in `User=<user>`, `Session=plasma.desktop` (Wayland session in `/usr/share/wayland-sessions/`); no GNOME `ubuntu-desktop`.
4. **Kernel modeset / EDID boot args**: `nvidia-drm.modeset=1` plus (when EDID override is active) `video=<CONN>:e drm.edid_firmware=<CONN>:edid/ws-monitor-edid.bin` — EDID binary placed in `/usr/lib/firmware/edid/`, `update-grub` and `update-initramfs -u`, verified with `lsinitramfs` before reboot.
5. **Sunshine host (pinned `.deb`)**:
   ```bash
   curl -fL -o /var/cache/ws/sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb \
     https://github.com/LizardByte/Sunshine/releases/download/v2026.914.233613/sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb
   cd /var/cache/ws
   echo "c38e9c705f650f8705f61702717e99bec34044c5028fcb8f23a08fe041292c21  sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb" | sha256sum -c -
   apt-get install -y ./sunshine_2026.914.233613-1+ubuntu24.04_amd64.deb
   ```
   Ensures `cap_sys_admin` capability if `capture = kms` (`getcap "$(readlink -f "$(command -v sunshine)")"` then `setcap cap_sys_admin+p` if absent), adds user to `input,video,render` groups, enables user service `app-dev.lizardbyte.app.Sunshine.service` with lingering enabled.
6. **Initial `sunshine.conf`** (`~/.config/sunshine/sunshine.conf`):
   ```ini
   encoder = nvenc
   capture = kms
   hevc_mode = 3
   av1_mode = 1
   nvenc_preset = 4
   nvenc_twopass = quarter_res
   nvenc_spatial_aq = enabled
   min_log_level = info
   global_prep_cmd = []
   ```
   (`output_name` written from verified connector string in Phase 1; `capture = kwin` configured instead if Phase 0 selects KWin fallback.)

---

# Part B — Workflow After Implementation (Phase 1–2 Complete)

> **Not runnable yet.** The `scripts/ws.ps1` CLI and Terraform module below will be created only after you approve the design documents. Once implemented, these commands will run from `~/src/github/nam20485/az-cloud-ws` on your Debian 13 machine (no `cd` into subfolders needed).

## 8. One-Time Project Configuration

1. Copy `infra/terraform/terraform.tfvars.example` to `infra/terraform/local.auto.tfvars` (gitignored) and fill:
   - `location = "westus3"`
   - `vm_size = "Standard_NV12ads_A10_v5"`
   - `admin_username` (fixed across reprovisions — keeps UID ownership stable on `/home`)
   - `admin_ssh_public_key_path` (e.g. `/home/<you>/.ssh/az-cloud-ws_ed25519.pub`)
   - `allowed_source_cidrs` (e.g. `["<your-home-public-ip>/32"]`, or pass `-RefreshAccess` on `up`)
   - `eviction_policy = "Deallocate"` (or `"Delete"`)
   - `hdr_mode = "Auto"` (or `"Hdr10"` / `"Sdr10Bit"` explicitly after Phase 0)
2. Generate a dedicated SSH keypair if one doesn't exist (never overwrite an existing personal key):

   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/az-cloud-ws_ed25519 -C "az-cloud-ws" -N ""
   ```

3. Confirm Azure auth & provider init:
   - `az login` + `az account set --subscription ...`
   - `terraform -chdir=infra/terraform init` (also done automatically by `ws.ps1 up` when `.terraform` is missing).

## 9. Daily Operator Commands

Run from the project root:

| Task | Command | What happens / what it costs |
|---|---|---|
| Start or deploy workstation | `pwsh ./scripts/ws.ps1 up` | If VM doesn't exist: `terraform apply` + cloud-init. If deallocated: `az vm start` (retries capacity errors). Verifies `/home` mounted and Sunshine listening. |
| Stop compute to save money | `pwsh ./scripts/ws.ps1 down` | `az vm deallocate` — compute billing stops. **Local temp `/mnt` is wiped.** Still billed: `/home` disk ($34.56/mo), OS disk ($17.92/mo), static IP ($0.005/h ≈ $3.65/mo). |
| Check state | `pwsh ./scripts/ws.ps1 status` | Shows `powerState`, public IP, `/home` mount status, GPU/Sunshine health, VM size. |
| Refresh home IP allowlist | `pwsh ./scripts/ws.ps1 update-access` | Replaces NSG allowed source CIDRs with your current public IPv4 `/32` (only your IP — never `0.0.0.0/0`). |
| Open admin SSH | `pwsh ./scripts/ws.ps1 connect` | SSH into the VM as configured user. |
| Open Sunshine Web UI tunnel | `pwsh ./scripts/ws.ps1 connect -Tunnel` | Starts local SSH tunnel `127.0.0.1:47990` → VM `127.0.0.1:47990`; open `https://127.0.0.1:47990` in your browser. |
| Rebuild VM cleanly (keep `/home`) | `pwsh ./scripts/ws.ps1 reprovision` | Plan-checked replacement of **VM only**; `/home` disk (files, `~/.config/sunshine` pairing certs, Sunshine admin password hash, `gh`/git creds) survives untouched. |

### First-time pairing (one time only — pairing survives `reprovision`)

1. Run `pwsh ./scripts/ws.ps1 connect -Tunnel`.
2. In your local browser open **`https://127.0.0.1:47990`** (accept the self-signed certificate warning — Sunshine's own docs note this).
3. Create the **Sunshine Web UI admin username and password** on the first-run prompt. These are stored in `~/.config/sunshine/` on the persistent `/home` disk.
4. In local **Moonlight**, click **Add PC manually** and enter the VM's **public IP** (printed by `ws.ps1 status` / `up`). Click the host entry → Moonlight shows a 4-digit PIN.
5. Back in Sunshine Web UI (still open through the tunnel), open the **PIN** page, enter the 4-digit PIN, submit.
6. In Moonlight select the built-in **Desktop** app to start streaming the KDE Plasma desktop.
7. In Moonlight press **`Ctrl+Alt+Shift+S`** to open stats overlay: verify resolution (`3840x2160` or chosen mode), codec (`HEVC` Main10 / 10-bit), decode hardware acceleration, and RTT. On the host, `journalctl --user -u app-dev.lizardbyte.app.Sunshine` (or `~/.config/sunshine/sunshine.log`) should show `hevc_nvenc` and 10-bit / HDR color coding in `Hdr10` mode.

## 10. Day-2 Care and Cost Hygiene

- **Push or commit unfinished work** or keep it inside `/home` git repos — anything on `/mnt` (local temp caches/scratch) is wiped on `down`/deallocate or eviction.
- **Quit streams with `Ctrl+Alt+Shift+Q`** instead of just closing or minimizing the window, to stop video egress bytes and GPU load.
- **Check Azure Cost Analysis weekly** filtered by tag `Project = az-cloud-ws` (and check Bandwidth egress separately — egress from Moonlight streaming is one of the largest variable line items after compute).
- **Back up `/home` periodically** (deallocated is cleanest):
  ```bash
  # Example run while workstation is down (deallocated) — create snapshot in westus3
  DISK_ID=$(terraform -chdir=infra/terraform output -raw home_disk_id)   # exported in Phase 1 outputs
  az snapshot create -g rg-az-cloud-ws -n ws-home-snap-$(date +%Y%m%d) --source "$DISK_ID" --sku Standard_LRS
  ```
  Snapshots incur storage cost (~LRS snapshot capacity used). Clean up old snapshots you no longer need.
- **Never run** `terraform destroy` from inside `infra/terraform/` as a teardown habit. The `/home` disk resource carries `prevent_destroy = true` so Terraform will refuse to destroy it; if you ever intend a full decommission including deleting `/home` data, snapshot `/home` first and remove the lifecycle guard **manually and deliberately**.

## 11. Troubleshooting Quick Reference

Full diagnostics table is in [`02-architecture-guide.md` §7](02-architecture-guide.md#7-failure-modes-and-diagnostics). Top operator checks:

- **`up` hangs/retrying capacity errors**: `ws.ps1 up` retries capacity errors only (not quota/auth errors). Check `ws.ps1 status` and `04-setup-guide.md` §5.2 quota numbers. If persistent, let SKU fallback run or try `NV6ads_A10_v5` via `-Size Standard_NV6ads_A10_v5`.
- **SSH warns host key changed after `reprovision`**: expected on fresh OS disk with static public IP. After confirming it matches the VM you just created (`az vm show -d ...` powerState/IP and your action), remove old cached key:
  `ssh-keygen -R <public-ip>` then reconnect (`ws.ps1 connect`).
- **Moonlight connects but picture looks SDR/washed out**: check both sides — local monitor HDR still enabled (`kscreen-doctor -o | grep HDR`), Moonlight HDR checkbox on, and host session HDR enabled (`kscreen-doctor -o` over SSH on VM shows `HDR: enabled`). If Phase-0 set mode to `Sdr10Bit`, host is intentionally in SDR (HDR mode on host would cause wrong-looking washed-out PQ mapping if stream is SDR).
- **Sunshine Web UI won't load over tunnel**: confirm VM is running and bootstrap completed (`ws.ps1 status`), confirm tunnel process still alive (`ws.ps1 connect -Tunnel` re-opens it if needed), and verify port on VM `ss -ltn | grep 47990` over SSH.
- **After eviction VM is off**: on `Deallocate` policy Azure does not auto-restart standalone Spot VMs — run `pwsh ./scripts/ws.ps1 up`.
