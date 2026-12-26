# Contributing to sleep-doctor

Thanks for helping. The goal: **find the real reason a PC will not sleep or will not stay asleep, fix only that, and never leave a PC worse off.** Every fix is explained, targeted and undoable.

You can help without writing code:

- **Report a real case.** Run `scan` and `history`, and open an issue with what you saw (remove anything private). Wake-up causes we have not seen yet are the most useful thing you can send.
- **Translate a wake source.** If your Windows is not in English and `history` shows a cause as "Unknown" that Windows does name, send the event text.
- **Suggest a check** with a source (Microsoft documentation or your own before/after).

## How the code is laid out

```
sleepdoc.ps1         entry point: menu and commands (scan, fix, undo, history, study)
Start.bat            double-click launcher
src/Platform.ps1     the ONLY place that touches Windows (powercfg, registry, event log, scheduled tasks)
src/Parse.ps1        pure functions that read powercfg text and wake events
src/Core.ps1         check registry, facts, undo journal, apply/undo engine
src/Ui.ps1           text menu and output
checks/*.ps1         one file per check
tests/               test runner, a fake Windows, made-up PCs, and the tests
```

A check never calls Windows directly. It calls small functions from `src/Platform.ps1`. The tests swap those for an in-memory fake (`tests/FakePlatform.ps1`), so every fix can be applied and undone on any computer in a second.

## Adding a check

1. Create `checks/<your-id>.ps1` with `Register-SdCheck @{ ... }`. Look at `checks/lid-action.ps1` for a simple one and `checks/wake-devices.ps1` for one with a list of choices.
2. Required fields: `Id`, `Name`, `Impact` (Big, Medium, Small), `Why`, `Test`. A fix (`Kind = 'Change'`, the default) also needs `Apply` and `Undo`. Add `Tradeoff`: what the user gives up.
3. `Test` gets the facts and returns `New-SdResult` with `Recommended` only when the records show it is causing a problem.
4. `Apply` returns the data `Undo` needs to put things back exactly. Return `$null` if it changed nothing.
5. Add a made-up PC to `tests/Profiles.ps1` if none has your problem, and add tests to `tests/Checks.Tests.ps1`: the check finds it, the fix changes it, undo restores the fake machine exactly (`Get-SdFakeState` before and after).

### Reading Windows output

powercfg's text is translated into the Windows language. Only rely on parts that are not: GUIDs, `0x` values, the `[PROCESS]` / `[SERVICE]` / `[DRIVER]` tags, the request category names (`SYSTEM:`, `DISPLAY:`) and device names. Add a sample in another language to `tests/Parse.Tests.ps1` when you can.

## Running the tests

No extra modules needed. On Windows:

```powershell
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
```

With PowerShell 7 on any system:

```bash
pwsh -File tests/Run-Tests.ps1
pwsh -File tests/Run-Tests.ps1 -Filter hibernate    # only tests whose name contains "hibernate"
```

The same tests run on every pull request (Windows PowerShell 5.1, PowerShell 7 on Windows and Linux), plus a read-only `scan` on a real Windows machine.

## Style

- Windows PowerShell 5.1 compatible: no `??`, `?.`, ternaries, `&&`, `ConvertFrom-Json -AsHashtable`. The lint tests catch these.
- Plain ASCII in `.ps1` and `.bat` files.
- Never name a variable `$IsWindows`, `$Host`, `$Input` or another automatic variable.
- Text the user reads: short, plain words. Say what happens and what it costs.
