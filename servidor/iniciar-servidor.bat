@echo off
title Controle de Caixa - Servidor
cd /d "%~dp0"

if not exist ".env" (
  echo.
  echo  Ainda nao foi configurado.
  echo  Feche esta janela e de dois cliques em configurar.bat primeiro.
  echo.
  pause
  exit /b 1
)

if not exist "node_modules" (
  echo Instalando bibliotecas - so na primeira vez...
  call npm install || (echo Falhou o npm install. & pause & exit /b 1)
)

if not exist ".setup-feito" (
  echo Preparando o banco - so na primeira vez...
  call npm run setup || (echo Falhou o setup. & pause & exit /b 1)
  echo ok> .setup-feito
)

echo.
echo Ligando o servidor. Deixe esta janela aberta enquanto a loja estiver funcionando.
call npm run dev
pause
