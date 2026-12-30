@echo off
chcp 65001 >nul
setlocal EnableExtensions EnableDelayedExpansion
title Smart Room Rental - Mobile

rem ====================================================================
rem  Chạy nhanh app mobile: Docker (Postgres + Redis) -> Backend -> Máy ảo -> Flutter
rem
rem  Cách dùng (double-click hoặc gõ trong cmd):
rem    run-mobile.cmd           Chạy app quản lý (flavor manager)
rem    run-mobile.cmd gate      Chạy app kiosk cổng (flavor gate)
rem    run-mobile.cmd stop      Tắt máy ảo, backend và Postgres/Redis
rem ====================================================================

rem ---- Cấu hình (sửa nếu máy bạn khác) ----
set "FLUTTER=D:\flutter\bin\flutter.bat"
set "SDK=%LOCALAPPDATA%\Android\Sdk"
set "ADB=%SDK%\platform-tools\adb.exe"
set "EMULATOR=%SDK%\emulator\emulator.exe"
set "AVD=Pixel_API_36"
set "MVN=%USERPROFILE%\.m2\wrapper\dists\apache-maven-3.9.10\e5402a93\bin\mvn.cmd"
set "DOCKER_DESKTOP=C:\Program Files\Docker\Docker\Docker Desktop.exe"
set "BACKEND_PORT=8081"
rem Ổ ảo trỏ vào thư mục dự án, vì dấu & trong "Mobile&Pervasive" làm Gradle/Maven lỗi
set "DRIVE=R:"

set "FLAVOR=manager"
set "TARGET=lib/main.dart"
if /i "%~1"=="gate" (
  set "FLAVOR=gate"
  set "TARGET=lib/main_gate.dart"
)
if /i "%~1"=="stop" goto :stop

rem ---- 1. Ổ ảo R: -> thư mục gốc dự án ----
for %%I in ("%~dp0..") do set "ROOT=%%~fI"
if not exist "%DRIVE%\mobile\pubspec.yaml" (
  subst %DRIVE% "%ROOT%" || (echo [LOI] Không tạo được ổ %DRIVE%. Đổi DRIVE trong file này sang chữ cái khác. & goto :fail)
)
echo [1/5] Ổ %DRIVE% -^> dự án

rem ---- 2. Docker + Postgres/Redis ----
docker info >nul 2>&1
if not errorlevel 1 goto :docker_ok
echo [2/5] Đang bật Docker Desktop...
start "" "%DOCKER_DESKTOP%"
set /a n=0
:wait_docker
timeout /t 3 /nobreak >nul
docker info >nul 2>&1
if not errorlevel 1 goto :docker_ok
set /a n+=1
if !n! lss 60 goto :wait_docker
echo [LOI] Docker không khởi động được.
goto :fail
:docker_ok
echo [2/5] Bật Postgres + Redis...
pushd %DRIVE%\
docker compose -p se405-nhom09-quanlyphongtro -f docker-compose.dev.yml up -d || (popd & echo [LOI] docker compose thất bại. & goto :fail)
popd

rem ---- 3. Backend Spring Boot (cửa sổ riêng) ----
netstat -ano | findstr /r /c:":%BACKEND_PORT% .*LISTENING" >nul
if errorlevel 1 (
  echo [3/5] Bật backend ở cổng %BACKEND_PORT% ^(cửa sổ "Backend %BACKEND_PORT%"^)...
  if exist "%MVN%" (
    start "Backend %BACKEND_PORT%" cmd /k "cd /d %DRIVE%\backend && set SERVER_PORT=%BACKEND_PORT%&& set SPRING_PROFILES_ACTIVE=dev&& call "%MVN%" spring-boot:run"
  ) else (
    start "Backend %BACKEND_PORT%" cmd /k "cd /d %DRIVE%\backend && set SERVER_PORT=%BACKEND_PORT%&& set SPRING_PROFILES_ACTIVE=dev&& call %DRIVE%\backend\mvnw.cmd spring-boot:run"
  )
) else (
  echo [3/5] Backend đã chạy sẵn ở cổng %BACKEND_PORT%.
)

rem ---- 4. Máy ảo Android ----
set "DEVICE="
for /f "tokens=1" %%d in ('call "%ADB%" devices ^| findstr /r /c:"^emulator-[0-9]*.device$"') do set "DEVICE=%%d"
if not defined DEVICE (
  echo [4/5] Bật máy ảo %AVD%...
  start "" "%EMULATOR%" -avd %AVD% -no-boot-anim
  "%ADB%" wait-for-device
  for /f "tokens=1" %%d in ('call "%ADB%" devices ^| findstr /r /c:"^emulator-[0-9]*.device$"') do set "DEVICE=%%d"
)
if not defined DEVICE set "DEVICE=emulator-5554"
set /a n=0
:wait_boot
set "BOOT="
for /f %%b in ('call "%ADB%" -s %DEVICE% shell getprop sys.boot_completed 2^>nul') do set "BOOT=%%b"
if "!BOOT!"=="1" goto :boot_ok
set /a n+=1
if !n! gtr 100 (echo [LOI] Máy ảo không boot xong. & goto :fail)
timeout /t 3 /nobreak >nul
goto :wait_boot
:boot_ok
echo [4/5] Máy ảo %DEVICE% sẵn sàng.

rem ---- Chờ backend mở cổng ----
set /a n=0
:wait_backend
netstat -ano | findstr /r /c:":%BACKEND_PORT% .*LISTENING" >nul
if not errorlevel 1 goto :backend_ok
set /a n+=1
if !n! equ 1 echo       Đang chờ backend khởi động...
if !n! gtr 200 (echo [LOI] Backend không lên. Xem cửa sổ "Backend %BACKEND_PORT%". & goto :fail)
timeout /t 3 /nobreak >nul
goto :wait_backend
:backend_ok

rem ---- 5. Flutter ----
echo [5/5] Chạy app flavor %FLAVOR% (r = hot reload, R = hot restart, q = thoát)
echo       Đăng nhập admin: 0900000000 / Admin@1234
cd /d %DRIVE%\mobile
call "%FLUTTER%" run -d %DEVICE% --flavor %FLAVOR% -t %TARGET% --dart-define=API_BASE_URL=http://10.0.2.2:%BACKEND_PORT%
echo.
echo Đã thoát app. Gõ "run-mobile.cmd stop" để tắt máy ảo, backend và database.
pause
exit /b 0

:stop
echo Tắt máy ảo...
for /f "tokens=1" %%d in ('call "%ADB%" devices ^| findstr /r /c:"^emulator-[0-9]*.device$"') do "%ADB%" -s %%d emu kill
echo Tắt backend cổng %BACKEND_PORT%...
for /f "tokens=5" %%p in ('netstat -ano ^| findstr /r /c:":%BACKEND_PORT% .*LISTENING"') do taskkill /PID %%p /T /F >nul 2>&1
echo Tắt Postgres + Redis...
if exist "%DRIVE%\docker-compose.dev.yml" (
  pushd %DRIVE%\
) else (
  pushd "%~dp0.."
)
docker compose -p se405-nhom09-quanlyphongtro -f docker-compose.dev.yml stop >nul 2>&1
popd
echo Xong.
pause
exit /b 0

:fail
pause
exit /b 1
