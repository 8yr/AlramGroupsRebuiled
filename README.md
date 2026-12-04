# AlramGroupsRebuiled

A rebuilt version of the **AlarmGroups** jailbreak tweak for the iOS Clock app, with support for **modern iOS versions** and **rootless jailbreaks (Dopamine / ElleKit)**.

---

## Why this project exists

The original **AlarmGroups** tweak by **Fouad Raheb** is a great tweak, but it is no longer updated and does not support newer iOS versions or rootless jailbreaks.

I contacted Fouad and asked whether he could add support for the newer iOS versions. He said he **could not**, so I decided to **rebuild** the tweak from scratch ("rebuiled") so it works on modern iOS and rootless jailbreaks.

This project is an independent reimplementation. The original source code is not public, so the feature set and behavior were recreated by analyzing the original tweak and the modern Clock app internals.

---

## Features

- **Alarm groups** inside the Clock app.
- **Inline group sections** in the alarm list (alarms are shown under their group headers).
- **Create / rename / delete** groups.
- **Add / remove** individual alarms to/from a group via the long-press context menu.
- **Enable / disable an entire group** with a single On/Off switch in the group cell.
- **Delete a group together with all of its alarms**, even if the alarms are currently enabled.
- **Generate alarms**: create a series of alarms from a start time, a number of repetitions, and an interval — using wheel pickers (time picker + picker wheels).
- **Persistence**: groups are saved and restored across app launches.

---

## Compatibility

| Item | Value |
|------|-------|
| Tested device | iPhone 12 Pro Max |
| Tested iOS | 16.6.1 |
| Jailbreak | Dopamine (rootless) |
| Injection | ElleKit |
| Architecture | `iphoneos-arm64` (rootless) |

- Built as a **rootless** package (files installed under `/var/jb`).
- Intended for iOS 15–16 with a rootless jailbreak (Dopamine / ElleKit). Other versions/configurations are untested.
- The tweak targets the Clock app (`com.apple.mobiletimer`).

---

## How it works

- Hooks `MTAAlarmTableViewController` (the alarm list in the Clock app).
- Uses the private `MTAlarmDataSource`, `MTAlarm` and `MTAlarmManager` classes to read and modify alarms.
- The alarm list is built from the controller's `_sections`; the last section is the alarms section. AlramGroupsRebuiled remaps the rows of that section to inject group header rows and reorder alarms by group without breaking the app's own data source.
- Groups are stored as an array of dictionaries in `NSUserDefaults` (key `AG16Groups`).
- Enabling/disabling a group updates every alarm in it through `MTAlarmManager`.
- Deleting a group removes all of its alarms through `MTAlarmManager` and then removes the group.

---

## Installation

1. Make sure you are on a **rootless** jailbreak (Dopamine / ElleKit) that provides `/var/jb`.
2. Install the `.deb` using **Sileo**, **Filza**, or `dpkg`:
   ```bash
   dpkg -i AlramGroupsRebuiled_1.0.0_iphoneos-arm64.deb
   ```
3. Respring or relaunch the **Clock** app.

---

## Building from source

Requirements:

- [Theos](https://theos.dev) with an iOS SDK (tested with iPhoneOS 16.5 SDK)
- Xcode command line tools
- `ldid` for signing

```bash
export THEOS=~/theos
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

The resulting package will be in `packages/`.

---

## Usage

1. Open **Clock → Alarm**.
2. Tap **Alarm Groups ›** (top of the list) or **Groups** (navigation bar).
3. Create a new group with **+**.
4. Go back to the alarm list and **long-press** an alarm → **Add to Group**.
5. The alarm list now shows the group header and its alarms underneath.
6. Use the **On/Off switch** in a group cell to enable or disable the whole group.
7. To remove a group and all its alarms, open the group → **Delete Group & Alarms** (or swipe left on the group).

### Generate Alarms

Open a group → **Generate Alarms…** → choose:

- Label
- First alarm time (wheel)
- Repetitions (wheel)
- Interval in minutes (wheel)

Then tap **Generate**. The alarms are created and added to the group.

---

## Known limitations

- This is a **reimplementation**, not the original source. The UI and behavior are close to the original but not byte-identical.
- Tested only on iOS 16.6.1 (Dopamine, iPhone 12 Pro Max).
- Uses private APIs and may break on future iOS versions.

---

## Credits

- **Original AlarmGroups** concept and tweak: **Fouad Raheb**.
- Rebuild for modern iOS and rootless jailbreaks: **mba**.

---

## Disclaimer

This project is not affiliated with Apple or with the original author. Use it at your own risk. Jailbreaking and using private APIs can void warranties and may cause instability.
