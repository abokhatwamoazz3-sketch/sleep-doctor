# Changelog

## 0.1.0 (first release)

- Scan with 10 checks: 9 undoable fixes and a night wake-up report.
- Reads why the PC woke up (Windows event log), what keeps it awake now (`powercfg /requests`), which devices and scheduled tasks may wake it, and the sleep, lid, hibernate, wake-timer and media-sharing settings.
- Works on every Windows language: it reads GUIDs, hex values and device names, never translated text.
- Undo journal for every change.
- `history`: night wake-ups per cause, and the rate before and after your fixes.
- `study`: opens Windows' Sleep Study report on Modern Standby laptops.
- Test suite with a simulated Windows; every fix is checked to undo exactly.
