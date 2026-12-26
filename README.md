# sleep-doctor

Find out why a Windows PC will not go to sleep, wakes up by itself at night, or drains its battery while "asleep" in a bag, and fix it with changes you can undo.

- **It tells you the real cause.** Windows records every wake-up and what caused it, and knows what is keeping the PC awake right now. sleep-doctor reads those records and says it in plain words: "your mouse woke the PC 4 times at night", "a Chrome tab is playing a video", "Windows Update woke it at 3 AM".
- **It fixes the cause, not the symptom.** Each fix targets one thing (a lid setting, a wake timer, one device, one scheduled task, one app) and says what you give up.
- **Every change can be undone.** Each one is saved to a journal, and `undo` puts it back exactly.
- **Before and after.** `history` shows how many night wake-ups you had before your fixes and since.
- **Works in every Windows language.** It reads settings by their IDs and values, not by translated text.

Windows 10 and 11. Runs on the Windows PowerShell that is already on every Windows PC, so there is nothing to install.

> Status: version 0.1. The logic is covered by automated tests on a simulated Windows. It has not had many runs on real PCs yet. Please [report what you see](../../issues/new?template=bug_report.md), good or bad.

## Quick start

1. Download the ZIP (green **Code** button > **Download ZIP**) and extract it.
2. Double-click **Start.bat**. Click **Yes** when Windows asks for administrator rights.
3. In the menu:
   - **1. Scan** to see what is wrong (changes nothing).
   - **2. Fix** to choose what to change. Type `R` for everything marked Recommended.
   - **3. History** a few days later, to compare night wake-ups before and after.

Changed your mind? **5. Undo** puts every change back.

From a PowerShell window:

```powershell
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 scan          # look only
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 fix           # choose fixes
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 fix -Yes      # apply all Recommended fixes with the suggested choices
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 fix -Yes -Only lid-action,hibernate-after
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 history       # wake-ups per cause, before and after
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 history -Days 30
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 study         # battery drain in sleep (newer laptops)
powershell -ExecutionPolicy Bypass -File .\sleepdoc.ps1 undo -All     # put everything back
```

## Which problem do you have?

| You see this | The usual causes | What sleep-doctor does |
|---|---|---|
| The PC wakes up by itself at night | A scheduled task with a wake timer (Windows Update, an app updater), automatic maintenance at 2 AM, a mouse or network adapter allowed to wake it | Shows which one did it and how often, then turns off only that: wake timers, maintenance wake-up, the device, or the single task |
| The PC never goes to sleep | "Sleep after: Never", a browser tab or music app holding it awake, an audio driver that keeps the speakers open, media sharing set to block sleep | Shows what is holding it awake right now in plain words, sets a sleep timer, and can tell Windows to ignore one app or driver |
| The laptop is hot or empty after a day in the bag | The lid is set to "Do nothing" on battery, or a Modern Standby laptop stays half awake and never hibernates | Makes the lid put it to sleep on battery, and has it hibernate after 2 hours asleep so it stops draining |

## Everything it checks

| Check | Fix | What you give up |
|---|---|---|
| `lid-action` Closing the lid on battery does nothing | Sleep when the lid closes on battery (plugged-in is not changed) | A download or music will not keep going with the lid shut on battery |
| `sleep-timeout` Sleep after: Never | 15 minutes on battery, 30 plugged in (you choose which) | Apps that do not tell Windows they are busy can be paused |
| `hibernate-after` Never hibernates while asleep on battery | Turn hibernation on if needed, hibernate after 2 hours (Modern Standby) or 3 hours asleep | Waking takes a few seconds longer after that; a hibernation file about half your memory size |
| `wake-timers` Scheduled tasks may wake the PC | Turn wake timers off | Updates and maintenance run when you next use the PC instead of at night |
| `maintenance-wake` Automatic maintenance may wake the PC | Do not wake for maintenance | Maintenance runs the next time the PC is on and idle |
| `wake-devices` Mice, network adapters and USB hubs may wake the PC | Stop the devices you pick from waking it (keyboards are never pre-selected) | Wake it with the keyboard or power button |
| `wake-tasks` Individual tasks marked "Wake the computer to run" | Clear that one setting on the tasks you pick | The task runs the next time the PC is awake |
| `sleep-blockers` Apps or drivers keeping it awake right now | Tell Windows to ignore that app or driver (`powercfg /requestsoverride`) | The PC can sleep while that app plays, if you are not touching the PC |
| `media-sharing` Media sharing set to "Prevent idling to sleep" | Allow sleep | A long pause while streaming to a TV can let the PC sleep |
| `night-wakes` What woke the PC between midnight and 6 AM | Report only | - |

Things it never does: turn off Windows Update, override Windows Update, file sharing or Remote Desktop requests, change BIOS settings, or touch keyboards.

## How it decides

- **Recommended** means the records show this is causing your problem, for example the mouse really did wake the PC at night, or a Modern Standby laptop never hibernates.
- **Optional** means it could cause the problem, but nothing shows it did yet.
- Wake-ups between midnight and 6 AM count as "at night". Wake-ups from the power button or the lid are yours and are not counted.

### "Unknown" wake-ups

If Windows only says "Unknown", the cause is usually outside Windows: Wake on LAN or an RTC alarm in the BIOS/UEFI setup, or a network adapter. sleep-doctor tells you this, but it does not change BIOS settings.

### Battery drain on newer laptops (Modern Standby)

Many laptops since about 2019 do not really sleep. "Modern Standby" keeps Wi-Fi and some apps running, like a phone, and can drain several percent an hour. The scan tells you if your laptop uses it. The `hibernate-after` fix is the single most useful change for these laptops. `study` opens Windows' own Sleep Study report, which shows each sleep session and how fast the battery drained.

## Where things are kept

- Undo journal: `%LOCALAPPDATA%\SleepDoctor\journal.json`
- Logs of every run: `%LOCALAPPDATA%\SleepDoctor\logs`

Nothing is sent anywhere.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). The tests run on any computer (Windows, macOS or Linux) with PowerShell 7, using a simulated Windows. Ideas to start with are in [docs/GOOD_FIRST_ISSUES.md](docs/GOOD_FIRST_ISSUES.md).

## License

MIT
