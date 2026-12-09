@echo off
cd /d "%~dp0"
title Compilador MHplay Taquilla (.NET Framework - Windows 7/8/10/11)

echo ============================================================
echo   MHplay Taquilla - Generador de Ejecutable Independiente
echo   Compatible con Windows 7 SP1, 8, 10 y 11 (32 y 64 bits)
echo ============================================================
echo.

if not exist "Program.cs" (
  echo [ERROR] No se encuentran los archivos .cs en esta carpeta.
  echo.
  echo IMPORTANTE: Si abriste el archivo .bat directo desde dentro del .zip,
  echo primero haz clic derecho en el .zip y selecciona "Extraer todo...".
  echo Luego entra a la carpeta extraida y ejecuta COMPILAR-EXE-WINDOWS.bat.
  echo.
  pause
  exit /b 1
)

set "CSC="
if exist "%SystemRoot%\Microsoft.NET\Framework\v4.0.30319\csc.exe" set "CSC=%SystemRoot%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if "%CSC%"=="" if exist "%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe" set "CSC=%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if "%CSC%"=="" (
  echo [ERROR] No se encontro .NET Framework 4.x en esta PC.
  echo Instala Microsoft .NET Framework 4.8 ^(gratis^) y vuelve a ejecutar este archivo.
  echo.
  pause
  exit /b 1
)

echo Carpeta actual: %CD%
echo Compilador encontrado: %CSC%
echo Compilando MHplay-Taquilla.exe ...
echo.

"%CSC%" /nologo /target:winexe /optimize+ /platform:anycpu32bitpreferred /win32icon:app.ico /out:MHplay-Taquilla.exe /resource:app.ico,MHplayTaquilla.app.ico /resource:logo.png,MHplayTaquilla.logo.png /resource:update_icon.png,MHplayTaquilla.update_icon.png /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll AssemblyInfo.cs BuildInfo.cs Program.cs Models.cs Theme.cs ApiClient.cs ThermalPrinter.cs UpdateChecker.cs LoginForm.cs MainPosForm.cs > compilar-log.txt 2>&1

if errorlevel 1 (
  type compilar-log.txt
  echo.
  echo [ERROR] La compilacion fallo. Revisa los mensajes de arriba o compilar-log.txt.
  echo Si ves errores de "async" o "await" en Windows 7, instala .NET Framework 4.8.
  echo.
  pause
  exit /b 1
)

del /Q compilar-log.txt >nul 2>&1
copy /Y App.config MHplay-Taquilla.exe.config >nul

echo ============================================================
echo   EXITO! Archivo generado: MHplay-Taquilla.exe
echo   Peso aproximado: menos de 1 MB. No requiere navegador.
echo ============================================================
echo.
echo Copia estos 3 archivos a cualquier PC de agencia:
echo   1. MHplay-Taquilla.exe
echo   2. MHplay-Taquilla.exe.config
echo   3. mhplay-config.ini
echo.
pause
