@echo off
title Controle de Caixa - Limpar dados de teste
cd /d "%~dp0"
echo.
echo  ATENCAO: apaga TODOS os produtos, lotes, entradas, vendas, caixas e historico.
echo  Usuarios e perfis continuam. Pode deixar o servidor ligado.
echo.
call npm run limpar
echo.
pause
