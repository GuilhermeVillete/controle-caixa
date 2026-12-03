@echo off
title Controle de Caixa - App
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 (
  echo.
  echo  Flutter nao encontrado. Instale o Flutter e coloque a pasta flutter\bin no PATH.
  echo.
  pause
  exit /b 1
)

if not exist "windows" (
  echo Criando os arquivos de Windows e Android - so na primeira vez...
  call flutter create --platforms=windows,android --project-name controle_caixa --org br.com.controlecaixa . || (echo Falhou o flutter create. & pause & exit /b 1)
)

echo Baixando as bibliotecas do app...
call flutter pub get || (echo Falhou o flutter pub get. & pause & exit /b 1)

echo.
echo Abrindo o app no Windows. A primeira vez demora alguns minutos para compilar.
echo O servidor precisa estar ligado - iniciar-servidor.bat.
echo.
call flutter run -d windows
pause
