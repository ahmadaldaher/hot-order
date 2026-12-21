@echo off
cd /d E:\hot_order
echo.
set /p MSG=Update note (press Enter for default): 
if "%MSG%"=="" set MSG=update
git add .
git commit -m "%MSG%"
git push
echo.
echo Done. Open the Actions tab on GitHub and wait for the green check.
pause
