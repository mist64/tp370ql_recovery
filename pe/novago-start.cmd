@echo on
rem Launched by winpeshl.ini (cmd /k, so this window never closes by itself).
echo ASUS NovaGo TP370QL installer - starting (wpeinit)...
wpeinit
echo wpeinit done. Looking for the USB stick...
set USB=
for %%d in (C D E F G H I J K L M N O P Q R S T U V Y Z) do if exist %%d:\novago\install.cmd set USB=%%d:
if not defined USB echo Could not find \novago\install.cmd on any drive.
if not defined USB goto :eof
echo Found stick at %USB%
call %USB%\novago\install.cmd
echo.
echo Installer ended. Type  wpeutil shutdown  to power off, or  %USB%\novago\install.cmd  to retry.
