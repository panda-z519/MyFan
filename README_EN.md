<p align="center">
  <img src="Resources/AppIcon.png" width="160" alt="MyFan app icon">
</p>

<h1 align="center">MyFan</h1>

<p align="center">
  Fan control and system monitoring in the menu bar of your Apple Silicon Mac<br>
  One-click presets · Temperature curve · Overheat alerts · CPU / RAM / Network / Battery at a glance
</p>

<p align="center">
  <a href="https://github.com/panda-z519/MyFan/releases/latest"><img src="https://img.shields.io/github/v/release/panda-z519/MyFan?label=release" alt="Latest release"></a>
  <a href="https://github.com/panda-z519/MyFan/releases"><img src="https://img.shields.io/github/downloads/panda-z519/MyFan/total?label=downloads" alt="Downloads"></a>
  <a href="https://github.com/panda-z519/MyFan"><img src="https://img.shields.io/badge/platform-macOS%2013%2B%20%C2%B7%20Apple%20Silicon-blue" alt="Platform: macOS 13+ · Apple Silicon"></a>
  <a href="https://linux.do"><img src="https://img.shields.io/badge/LINUX_DO-community-1a1a1a" alt="LINUX DO"></a>
  <a href="https://github.com/panda-z519/MyFan/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="License: MIT"></a>
</p>

<p align="center">
  <a href="https://github.com/panda-z519/MyFan/releases/latest"><b>⬇️ Download the latest version</b></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> | <b>English</b>
</p>

---

## Download and install

1. Open the [latest release](https://github.com/panda-z519/MyFan/releases/latest) and download **`MyFan-vX.Y.Z.dmg`**
   (the same page also offers `MyFan-vX.Y.Z.zip`, which works just as well once unzipped).
2. Open the dmg and drag **MyFan** onto the **Applications** folder next to it.
3. Launch MyFan from Applications or Launchpad. It appears in the menu bar at the top right of your screen.

### macOS blocks the first launch?

MyFan is not notarized by Apple, so the first launch shows a warning that macOS cannot verify the developer
or cannot open the app. Pick either option below; you only need to do it once:

- **Option 1 (recommended)**: open **System Settings > Privacy & Security**, scroll down to the message about
  MyFan, click **Open Anyway**, and confirm.
- **Option 2**: open Terminal, run the command below, then open MyFan again:

```bash
xattr -dr com.apple.quarantine /Applications/MyFan.app
```

### Requirements

| Item | Requirement |
| --- | --- |
| Chip | Apple Silicon (M1 or later) |
| System | macOS 13 Ventura or later |
| Fans | Single- and multi-fan Macs are supported; fanless models (such as MacBook Air) can use all the monitoring features |

> **⚠️ Please note**
> Changing fan speeds overrides part of macOS's own thermal management and, in extreme cases, could affect
> your hardware. Keep an eye on temperatures while you control the fans manually; you can hand control back
> to macOS with one click at any time.

---

## Features at a glance

| Feature | In one sentence |
| --- | --- |
| Menu bar panel | Click the menu bar icon to see temperature, every fan's speed, and system load in one place |
| Manual mode | Switch between System / Quiet / Balanced / Performance / Full speed with one click, then fine-tune with a slider |
| Curve mode | Draw a "hotter means faster" curve and let MyFan follow it |
| Overheat alerts | Get a notification and a panel banner when the chip stays too hot |
| Menu bar modules | Put CPU, RAM, network, and battery readings in the menu bar, each with its own detail view |
| Settings window | General, Control, Display, and Safety pages keep every option in one place |
| Welcome guide | Walks you through turning on fan control the first time you open MyFan |
| Automatic updates | New versions show up in the panel and install with a click |
| Languages | Simplified Chinese, English, and Spanish, following your system language by default |
| Safety | Safe default range and automatic restore, so the fans never get stuck in manual mode |

---

## Menu bar panel

<p align="center">
  <img src="docs/images/popover-curve.png" width="360" alt="Menu bar panel in Curve mode">
</p>

**What it is**: the panel that opens when you click MyFan in the menu bar. This is where you will spend most of your time.

**What's inside**:

- **Temperature gauge**: a large ring shows the chip temperature and changes color (Normal / Medium / Hot), so you can tell at a glance how warm your Mac is. The chip temperature is whichever is hotter of the average CPU core and average GPU temperatures; both are listed under the ring (for example "CPU 52°C · GPU 50°C"). The menu bar reading, the fan curve, and overheat alerts all use this value.
- **Fan cards**: one card per fan with its live speed. Macs with several fans show several cards. While a fan is still on its way, the card shows "→ Target xxxx RPM", and a fan starting from a standstill is marked **Starting**. For 6 seconds after you change a preset or mode, readings refresh every 0.25 seconds.
- **Mini metrics**: when the CPU, RAM, network, or battery module is on, a row of small cards shows the current values (CPU, RAM, and network also draw a short history chart).
- **Mode switch**: toggle between **Manual** and **Curve**.
- **Controls**: the five presets and slider, or the editable fan curve, depending on the mode (see below).
- **Overheat banner**: with overheat alerts on, a banner appears at the top when the chip stays too hot, with a **Switch to full speed** button.
- **Footer**: Settings, About, and Quit.

Every icon in the interface is drawn specifically for MyFan. The menu bar fan is a four-blade design whose color can follow the temperature or match the menu bar (choose in **Settings → Display**).

**Why it helps**: check temperatures and adjust the fans at any moment without opening a window.

---

## Manual mode

**What it is**: keeps the fans at a speed you choose, regardless of temperature, or hands them back to macOS with one click.

**How to use it**: choose **Manual** in the panel or on the **Control** page in Settings, then pick a preset:

| Preset | Good for | Fan speed | About (default range) |
| --- | --- | --- | --- |
| System | Letting macOS decide | Hands the fans back to automatic control | — |
| Quiet | Quiet work, late nights | Bottom of the allowed range | 28% |
| Balanced | Everyday use | 40% into the allowed range | 53% |
| Performance | Sustained heavy work such as compiling or exporting video | 70% into the allowed range | 71% |
| Full speed | Cooling down as fast as possible | Top of the allowed range | 90% |

- **System**: hands the fans back to macOS in two steps. The preset highlights right away and the fans first drop to their minimum speed; after 5 seconds without another choice, macOS takes over completely (and may stop the fans when the Mac is cool). If you pick another preset within those 5 seconds, the fans get there in about 2 seconds. To hand control back immediately, use **Restore Automatic Now** in **Settings > Safety**.
- **Fine-tuning**: apart from System, every preset can be adjusted further by **dragging the percentage slider**. The panel shows both the target percentage and the estimated speed.
- **Full speed respects the safety lock**: the default ceiling is 90%, so Full speed means 90%. It only reaches 100% after you turn on **Unlock extreme ranges** in **Settings → Safety**.
- **The allowed range depends on your Mac**: the floor is the higher of 20% and the fan's own minimum speed ratio. The "About" column shows typical values.
- The percentage is converted to each fan's own speed range, so multi-fan Macs need no extra setup.
- Fans take a few seconds to speed up or slow down after you switch presets. During that window (about 10 seconds), MyFan does not report a mismatch between the actual and requested speed.

**Why it helps**: spin the fans up before a game or a heavy job, or keep them low when you need quiet.

---

## Curve mode

**What it is**: a "temperature → fan speed" curve. MyFan reads the temperature continuously and adjusts the fans to match.

**How to use it**: choose **Curve**, then edit the curve directly in the panel or on the **Control** page in Settings:

| Action | Result |
| --- | --- |
| Drag a point | Changes the fan speed for that temperature |
| Double-click an empty spot | Adds a point there |
| Right-click a point | Deletes it (at least two points always remain) |

- The curve marks **where the current temperature sits** and the resulting target speed, live.
- The **Control** page also has **Add Point** and **Reset** buttons and shows the estimated speed for each point.

The default curve has five points: quiet when cool, ramping up from 70°C. Click **Reset** to bring it back:

| Chip temperature | 50°C | 60°C | 70°C | 80°C | 90°C |
| --- | --- | --- | --- | --- | --- |
| Fan speed | 30% | 40% | 55% | 75% | 90% |

**Why it helps**: quiet when your Mac is cool, aggressive cooling when it is hot, and nothing to manage once it is set.

<p align="center">
  <img src="docs/images/settings-control.png" width="720" alt="Settings window, Control page">
</p>

---

## Overheat alerts

**What it is**: MyFan lets you know when the chip stays too hot. It is on by default; adjust or turn it off in **Settings → Safety → Overheat alerts**.

**How to use it**:

| Setting | Default | Range |
| --- | --- | --- |
| Temperature threshold | 85°C | 50–105°C |
| Sustained for | 30 seconds | 5 seconds – 5 minutes |

- Once the chip temperature has stayed **above** the threshold for the chosen time, MyFan sends a system notification and shows a banner at the top of the panel, where **Switch to full speed** is one click away.
- The alert only clears after the chip cools to 5°C below the threshold, so it does not flicker around the limit. Notifications are at least 10 minutes apart.
- The first time an alert is needed, macOS asks whether MyFan may send notifications. If you decline, the panel banner still appears, and you can turn notifications on later in **System Settings > Notifications**.

**Why it helps**: catch sustained heavy load or poor ventilation early, without watching the temperature yourself.

---

## Menu bar modules

<p align="center">
  <img src="docs/images/module-cpu.png" width="420" alt="CPU module detail view">
</p>

**What it is**: four optional modules (CPU, RAM, network, and battery), all off by default. Once enabled they sit in the menu bar: CPU, RAM, and network each draw a small live chart, and battery shows the current charge.

**How to use it**: click a module on the **Display** page in Settings to show or hide it. Clicking a module in the menu bar opens its own detail view:

| Module | What the detail view shows |
| --- | --- |
| CPU | Usage history, chip model, core count (performance + efficiency), time awake, apps using the most CPU |
| RAM | Used / available, memory pressure (Normal / Elevated / High), apps using the most memory |
| Network | Live upload / download speed, interface, local IP, public IP, router, traffic totals for this session |
| Battery | Charge, charging state, time remaining or time to full, health, capacity, cycle count, battery temperature, power adapter wattage |

- **Per-app totals**: the CPU and memory lists group each app's main process with all of its child processes (Helper, Renderer, and so on). Memory uses the same measure as the Memory column in Activity Monitor and is always shown in GB.
- **Child processes**: click an app to expand its child processes (up to 8; the rest are combined into "N other processes"), and click again to collapse.

### Battery module

<p align="center">
  <img src="docs/images/module-battery.png" width="420" alt="Battery module detail view">
</p>

- Turn it on in **Settings → Display → Battery**; it is off by default. The menu bar then shows your charge, and a battery card joins the mini metrics in the panel.
- The detail view tells you whether the Mac is **Charging**, **On battery**, **Fully charged**, or **Plugged in, not charging**, and estimates the time remaining or the time to full.
- The **By charge** color style turns the icon rose below 20%, amber up to 50%, and cyan above.
- Battery data updates whenever macOS reports a change, with a fallback refresh every minute, so there is no constant polling.
- Desktop Macs have no internal battery, so the module is unavailable there and never appears in the menu bar.

You can also tailor the modules to your taste:

- **Display style**: Auto, Chart, or Compact. Compact draws each module as two small lines without the chart and uses short network units (such as 12K or 1.2M); Auto, the default, switches to Compact when 3 or more modules are on. With all four modules on, the menu bar items shrink from about 316 pt to about 201 pt in total.
- **Spacing**: Together, Tight, Normal, or Wide. Together joins the modules and the fan icon into one block, with the fan on the left and Network, CPU, RAM, and Battery to its right.
- **Graph length**: Compact, Medium, or Long (applies to the Chart style only).
- **Color style**: Multicolor, Mono, Gray, or **By load** (with your own thresholds and colors). The network module can use separate upload and download colors.
- **Position**: with the other spacings, a newly enabled module appears right next to the fan; hold ⌘ and drag an item in the menu bar to move it, and positions you have dragged are kept.

Every change shows up instantly in a simulated live preview.

**Why it helps**: see what is using your CPU and memory, how fast your network is, and how your battery is doing, without opening Activity Monitor.

---

## Settings window

Open it with **Settings** at the bottom of the panel. A sidebar on the left holds four pages:

| Page | What you can do |
| --- | --- |
| General | Language, temperature unit, performance mode, start at login, restore fans on quit, automatic update checks, show the welcome guide again |
| Control | Switch between Manual and Curve, set the manual target, edit the fan curve |
| Display | Menu bar fan icon (color, animation), temperature color thresholds, visibility and style of the CPU / RAM / network / battery modules |
| Safety | Authorize the privileged helper, check its status and fix it, unlock extreme ranges, overheat alerts, restore automatic control now |

**Performance mode** (on the **General** page):

- **Efficient** (default): updates values once per refresh and keeps the fan icon still, so MyFan stays light even when it runs all day.
- **Full**: plays every animation (such as the spinning fan icon), for Macs with power to spare.

---

## Welcome guide

<p align="center">
  <img src="docs/images/welcome.png" width="560" alt="Welcome guide window">
</p>

The first time you open MyFan, a welcome window walks you through setup:

1. **Turn on fan control**: click **Allow Fan Control**. System Settings opens; turn on MyFan under Login Items and enter your password once. The welcome window updates as soon as you are done.
2. **Open at login**: choose whether MyFan should appear in the menu bar every time you start your Mac.
3. **All set**: a few tips to get started.

You can skip any of this for now: temperature and system monitoring work without authorization. To see the guide again, use **Show Welcome…** in **Settings → General**.

---

## Automatic updates

- MyFan checks for new versions every 30 minutes and when your Mac wakes from sleep. Nothing about your Mac is sent.
- When an update is available, a card appears at the top of the panel: click **Update** to download it in the background, then **Install now**. The app quits and reopens by itself.
- Every update is digitally signed, and only updates that pass the signature check are installed.
- To stop automatic checks, turn off **Check for updates automatically** in **Settings → General**. You can still click **Check Now** at any time.

> After an update, macOS may occasionally ask you to allow MyFan's background item again in
> **System Settings > General > Login Items & Extensions**. Just follow the prompt.

---

## Languages

- The interface is available in **Simplified Chinese**, English, and Spanish.
- It follows your system language by default; pick a different one in **Settings → General → Language** and it switches immediately.

---

## Safety

Fan control touches hardware, so MyFan is designed with generous safety margins:

- **Read-only by default**: temperatures, fan speeds, and system load work without any authorization. Fan control starts only after you authorize it.
- **One narrow authorization**: fan control needs a small system helper that is installed only when you click to authorize it.
  It accepts a handful of fixed fan commands (set speed, restore automatic, and so on) plus one read-only query that returns each process's CPU time and memory footprint (no names, paths, or arguments), so the CPU / RAM rankings can list system processes such as WindowServer. It cannot do anything else, and never sees or stores your password.
- **Safe default range**: manual speeds are limited to between 20% (or the fan's own minimum, whichever is higher) and 90%.
  0% (fans stopped) or sustained 100% require turning on **Unlock extreme ranges** in **Settings → Safety**.
- **Double checks**: the helper re-validates every requested speed against the safe range, reads back the actual speed after writing, and retries if the system reverts it.
- **Contested control warning**: on recent chips, macOS may reclaim fan control under heavy load. When that happens the panel shows a warning and MyFan tries to reapply your setting.
- **Overheat alerts**: when the chip stays above the threshold (85°C for 30 seconds by default), MyFan sends a system notification and shows a panel banner,
  with a one-click switch to the manual **Full speed** preset (which still respects the safety lock). The alert clears 5°C below the threshold, notifications are at least 10 minutes apart, and you can adjust or turn it off on the **Safety** page.
- **Automatic restore**: if MyFan quits unexpectedly and the helper hears nothing from the app for about 3 minutes, it hands the fans back to macOS on its own.
- **Revoke at any time**: pick the **System** preset in Manual mode or click **Restore Automatic Now** on the **Safety** page to hand control back. To remove the helper completely, turn off MyFan's background item in **System Settings > General > Login Items & Extensions**.

---

## Privacy

- No Accessibility or other extra permissions, and no usage data collected.
- Notification permission is requested only when overheat alerts are on and the first notification is due (or when you turn the switch on). If you decline, only the panel banner is shown.
- MyFan connects to the internet in just two cases:
  - once when you open the network module's detail view, to look up your public IP (via `api.ipify.org`; you can also refresh it manually);
  - when checking for updates, to read the update feed from the release page.

---

## FAQ

**Why can't the slider reach 0% or 100%?**
That is the default safe range. If you really need it, turn on **Unlock extreme ranges** in **Settings → Safety**, and use it with care.

**I set a speed, but it changed back shortly after.**
On recent Apple Silicon, macOS may take back fan control under heavy load. MyFan shows a warning and reapplies your setting, but cannot guarantee it always wins.
Right after you switch presets, fans need a few seconds to change speed. That is normal, and the "Fan RPM is not matching the requested target" warning stays hidden for the first 10 seconds or so.

**After I pick System, why does it take a few seconds to hand the fans to macOS?**
That is a deliberate two-step handoff: MyFan first drops the fans to their minimum speed and hands them to macOS only after 5 seconds without another choice. If you pick another preset within those seconds, the fans get there in about 2 seconds; once macOS has stopped the fans, spinning them up again takes 7–10 seconds because of the fan controller's wake-up delay.

**After updating MyFan, I had to allow it in Login Items again.**
The app is ad-hoc signed, and macOS identifies the background helper by its code signature. When a new version changes the helper, macOS may treat it as a new background item, so allow it once more in **System Settings → General → Login Items & Extensions**.

**My Mac has no fans. Can I still use MyFan?**
Yes. MyFan recognizes it as passively cooled, and temperature monitoring and the menu bar modules work as usual.

**The menu bar icon is hidden behind the notch or I can't find it.**
Hold ⌘ and drag the icon to a new position. You can also set the display style to **Compact** and the spacing to **Together** in **Settings → Display** to take up less room.

**How do I uninstall MyFan?**
Click **Restore Automatic Now** in **Settings → Safety** and quit MyFan. Then turn off MyFan's background item in **System Settings > General > Login Items & Extensions**, and finally move MyFan from Applications to the Trash.

---

## Command-line tool (advanced)

MyFan ships with a command-line tool, `myfan`, at `MyFan.app/Contents/Resources/myfan`, for anyone who wants to look at the low-level data.
The commands below are read-only or dry runs and never change the fans:

```bash
/Applications/MyFan.app/Contents/Resources/myfan status
```

```bash
/Applications/MyFan.app/Contents/Resources/myfan temps --all
```

```bash
/Applications/MyFan.app/Contents/Resources/myfan set --percent 45
```

| Command | What it does |
| --- | --- |
| `status` | Model, chip, macOS version, fan count, and representative temperature (hotter of CPU / GPU) |
| `fans` | Current, minimum, maximum, and target speed of every fan |
| `temps [--all]` | CPU / GPU temperatures (average and max), the sensors used and where they came from; add `--all` to list every sensor |
| `doctor` | Checks whether fan control is available |
| `set` / `auto` / `curve` | Set a speed / restore automatic / run a curve, **dry run by default** |

Command-line safety rules:

- Write commands only print what they would do by default. A real write requires running with `sudo` plus both `--live` and `--i-understand`.
- Targets outside the fan's reported minimum / maximum, or percentages ≤10% or ≥95%, also need `--allow-dangerous`; 0 RPM needs both `--allow-zero --allow-dangerous`.
- After a live `curve` run exits, the fans are returned to automatic control.
- For everyday use, stick with the app; run `myfan help` for the full reference.

---

## Building from source (developers)

Requires Xcode with the macOS 26 SDK.

```bash
git clone https://github.com/panda-z519/MyFan.git
```

```bash
make ci-check
```

```bash
make stage
```

```bash
./scripts/build_and_run.sh run
```

| Command | What it does |
| --- | --- |
| `make ci-check` | Format check + build + tests |
| `make stage` | Builds `dist/MyFan.app` |
| `./scripts/build_and_run.sh run` | Builds and launches the app |
| `make install-dev` | Signs with your local Apple Development certificate and installs to `/Applications` |
| `make help` | Lists every command |

See [CONTRIBUTING.md](CONTRIBUTING.md) for development conventions.

### Releasing a new version

Releases are built by GitHub Actions; no Apple Developer account is needed:

1. Summarize the changes in `CHANGELOG.md`.
2. Push a version tag starting with `v`:

```bash
git tag v1.0.0
```

```bash
git push origin v1.0.0
```

The workflow runs the checks, packages the app, signs the update, and uploads `MyFan-vX.Y.Z.dmg`, `MyFan-vX.Y.Z.zip`, and `appcast.xml` to the release page.

---

## Community

Thanks to the [LINUX DO](https://linux.do) community, where MyFan is shared, discussed, and shaped by user feedback.

---

## License

MIT License. See [LICENSE](LICENSE) for details.
