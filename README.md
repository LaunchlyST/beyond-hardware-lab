# Beyond Hardware Lab v0.5.1

[Website](https://beyond-hardware-lab.saulpromo.chatgpt.site/) · [Windows download](https://beyond-hardware-lab.saulpromo.chatgpt.site/BeyondHardwareLab-Windows.zip)

Download the Windows ZIP, or use **Code → Download ZIP** here. Extract it, open PowerShell in the extracted directory, and run:

```powershell
.\Start-BeyondHardware.cmd enable
```

BEYOND HARDWARE LAB 0.5.1 — Windows browser control centre

1. Extract the complete ZIP to a writable folder and run Start-BeyondHardware.cmd enable.
2. The launcher scans Windows hardware and opens dist\index.html in your default browser. No separate desktop window opens.
3. The local dark dashboard displays your detected devices and automatically refreshes resource measurements while the PowerShell monitor is running. Keep that window open. Ctrl+C or closing PowerShell stops sampling; the dashboard retains its last sample and marks it paused when stale.
4. Use another PowerShell window in the same extracted folder to disable or check the saved status. The profile is saved locally. Reopen the launcher to resume.
5. Optional: run Start-BeyondHardware.cmd desktop for the native tools window: CPU and disk benchmarks, file compression, and Windows utilities.
6. hardware-report.json is saved beside the launcher. You may manually import it into the public dashboard. Your data is not uploaded; the online site cannot directly read your PC.

Commands (from the extracted folder):
  .\Start-BeyondHardware.cmd enable
  .\Start-BeyondHardware.cmd disable
  .\Start-BeyondHardware.cmd status
  .\Start-BeyondHardware.cmd test
  .\Start-BeyondHardware.cmd desktop
  .\Start-BeyondHardware.cmd

No admin privileges, cloud service, or paid API required. The launcher uses a process-only execution policy option to run the included script, without changing machine policy. Review the source before execution. Enterprise policy may block it.
Hardware which standard Windows counters cannot read is marked unavailable. GPU usage means busiest reported engine. This software does not manufacture physical hardware or modify system drivers.
