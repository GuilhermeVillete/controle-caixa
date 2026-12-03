@echo off
cd /d "%~dp0"
if not exist "servidor\.env" (
  echo Primeiro rode "1 - Configurar (primeira vez).bat".
  pause
  exit /b 1
)
rem Liga o servidor numa janela minimizada (se ja estiver ligado, essa janela fecha sozinha com aviso de porta em uso)
start "Controle de Caixa - Servidor" /min cmd /c "servidor\iniciar-servidor.bat"
echo Ligando o servidor...
timeout /t 6 /nobreak >nul
start "" "app\controle_caixa.exe"
