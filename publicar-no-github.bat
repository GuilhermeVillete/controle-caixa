@echo off
title Controle de Caixa - Enviar para o GitHub
cd /d "%~dp0"

where git >nul 2>nul
if errorlevel 1 (
  echo Git nao encontrado. Instale em https://git-scm.com e rode de novo.
  pause
  exit /b 1
)

if not exist ".git" (
  echo Preparando o repositorio local - so na primeira vez...
  git init -b main
  git remote add origin https://github.com/GuilhermeVillete/controle-caixa.git
)

git config user.name >nul 2>nul || git config user.name "GuilhermeVillete"
git config user.email >nul 2>nul || git config user.email "GuilhermeVillete@users.noreply.github.com"

rem Seguranca: o .env (senhas) nunca pode subir
git rm --cached -q servidor/.env 2>nul

git add -A
git commit -m "Atualizacao do Controle de Caixa"
echo.
echo Enviando para github.com/GuilhermeVillete/controle-caixa ...
echo (se abrir uma janela do GitHub pedindo login, autorize)
git push -u origin main
echo.
pause
