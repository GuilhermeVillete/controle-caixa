@echo off
title Controle de Caixa - Gerar pacote para download
cd /d "%~dp0"

if not exist "windows" (
  echo Rode o preparar-app.bat primeiro.
  pause
  exit /b 1
)

call flutter build windows --release || (echo Falhou a compilacao. & pause & exit /b 1)

set RAIZ=%~dp0..
set PACOTE=%RAIZ%\pacote\ControleCaixa
set ZIP=%RAIZ%\ControleCaixa-Windows.zip

echo Montando o pacote...
if exist "%RAIZ%\pacote" rmdir /s /q "%RAIZ%\pacote"
mkdir "%PACOTE%"

rem 1) App (o .exe e os arquivos que ele precisa)
xcopy /e /i /y "build\windows\x64\runner\Release" "%PACOTE%\app" >nul
if exist "servidor-padrao.txt" copy /y "servidor-padrao.txt" "%PACOTE%\app\servidor.txt" >nul

rem 2) Servidor, sem bibliotecas baixadas, sem senhas (.env) e sem marcas de instalacao
robocopy "%RAIZ%\servidor" "%PACOTE%\servidor" /E /XD node_modules dist /XF .env .setup-feito controle_caixa.env /NFL /NDL /NJH /NJS /NP >nul

rem 3) Atalhos e instrucoes da raiz do pacote
copy /y "%RAIZ%\pacote-modelo\*.*" "%PACOTE%\" >nul

echo Compactando em .zip...
powershell -NoProfile -Command "Compress-Archive -Path '%RAIZ%\pacote\ControleCaixa' -DestinationPath '%ZIP%' -Force" || (echo Falhou o .zip. & pause & exit /b 1)
powershell -NoProfile -Command "Compress-Archive -Path '%PACOTE%\app' -DestinationPath '%RAIZ%\ControleCaixa-App.zip' -Force" || (echo Falhou o .zip do app. & pause & exit /b 1)

echo.
echo Pronto! Arquivos para download / pen drive:
echo   %ZIP%   (app + servidor)
echo   %RAIZ%\ControleCaixa-App.zip   (so o app, para os outros computadores)
echo.
explorer /select,"%ZIP%"
pause
