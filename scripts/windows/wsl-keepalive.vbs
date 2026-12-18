' Keeps the WSL2 VM (and Docker/redroid containers) alive while Windows is logged in.
' Copy to %APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\wsl-keepalive.vbs
' Needed on Windows 10 (build 19045): no vmIdleTimeout option, WSL2 shuts down when idle,
' which stops dockerd and the redroid containers (port 6555 refuses connections).
Set sh = CreateObject("WScript.Shell")
sh.Run "wsl.exe -e sleep infinity", 0, False
