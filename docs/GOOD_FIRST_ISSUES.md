# Good first issues

Well-defined ideas that are a good way to learn the code. Open an issue saying you are taking one.

## New checks

1. **Hybrid sleep on desktops (advice).** Report whether hybrid sleep is on (setting `94ac6d29-73ce-41a6-809f-6363ba21b47e`) and explain what it does.
2. **USB selective suspend.** Some USB devices wake the PC more when it is off. Report the setting and add a test profile.
3. **Wake on LAN in the network adapter's advanced properties** ("Wake on Magic Packet", "Wake on pattern match"). Read them with `Get-NetAdapterAdvancedProperty` through a new Platform function and offer to turn off "pattern match" only.
4. **Fast Startup and "the PC turns itself on after shutdown".** Detect power-on events right after a shutdown and explain the BIOS "Power on by RTC / PCI-E" settings.
5. **Battery drain numbers.** Parse `powercfg /sleepstudy /xml` and show the drain per hour of the last few sleep sessions in `history`.

## Improvements

6. **`report` command.** Save the scan and history as a Markdown file people can attach to an issue.
7. **Localized output.** Move user-facing text into a strings file and add Spanish or another language.
8. **More wake-source samples.** Add real (anonymized) wake event messages in other Windows languages to `tests/Parse.Tests.ps1`.
9. **Desktop shortcut.** Offer to create a Start menu shortcut to `Start.bat`.
10. **Schedule a reminder.** After fixes, offer a one-time scheduled task that runs `history` in 3 days and shows the result.
