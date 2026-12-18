@echo off
rem Collect Windows setup (specialize / OOBE) logs onto this USB stick.
set OUT=%~d0\logs2
mkdir %OUT% 2>nul
for %%d in (C W) do if exist %%d:\Windows\Panther (
  xcopy /s /c /y /h %%d:\Windows\Panther %OUT%\%%d-panther\ >nul
  copy /y %%d:\Windows\INF\setupapi*.log %OUT%\ >nul 2>&1
  copy /y %%d:\Windows\Logs\CBS\CBS.log %OUT%\ >nul 2>&1
)
dir /s /b %OUT%
echo DONE - logs are in %OUT%
