# Configurador do Controle de Caixa: cria o .env, o banco e instala tudo.
# As senhas são digitadas só aqui, no seu PC. Nada vai para a internet nem para o chat.
Set-Location $PSScriptRoot
$Host.UI.RawUI.WindowTitle = 'Controle de Caixa - Configurar'

function Sair($msg) {
  Write-Host ''
  Write-Host $msg -ForegroundColor Red
  Write-Host ''
  Read-Host 'Aperte Enter para fechar'
  exit 1
}
function TextoDe($seguro) {
  $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($seguro)
  try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}

Write-Host ''
Write-Host '=== Configurar o servidor do Controle de Caixa ===' -ForegroundColor Cyan
Write-Host ''

# 1. Node.js
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Sair 'Node.js não encontrado. Instale a versão LTS em https://nodejs.org, feche esta janela e rode de novo.'
}
Write-Host ("Node.js: " + (node --version)) -ForegroundColor Green

# 2. PostgreSQL (psql)
$psql = (Get-Command psql -ErrorAction SilentlyContinue).Source
if (-not $psql) {
  $psql = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin\psql.exe' -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $psql) { Sair 'PostgreSQL não encontrado em C:\Program Files\PostgreSQL. Instale em https://www.postgresql.org/download/windows/ e rode de novo.' }
Write-Host "PostgreSQL: $psql" -ForegroundColor Green
Write-Host ''

if (Test-Path '.env') {
  $r = Read-Host 'Já existe um .env. Quer refazer? (s/n) [n]'
  if ($r -ne 's') { Write-Host 'Mantendo o .env atual.' } else { Remove-Item '.env' }
}

if (-not (Test-Path '.env')) {
  # 3. Banco
  $pgUser = Read-Host 'Usuário do PostgreSQL [postgres]'
  if (-not $pgUser) { $pgUser = 'postgres' }
  $pgPorta = Read-Host 'Porta do PostgreSQL [5432]'
  if (-not $pgPorta) { $pgPorta = '5432' }
  $pgSenha = TextoDe (Read-Host 'Senha do PostgreSQL (a que você criou ao instalar)' -AsSecureString)

  $env:PGPASSWORD = $pgSenha
  $null = & $psql -U $pgUser -h localhost -p $pgPorta -d postgres -tAc 'SELECT 1' 2>&1
  if ($LASTEXITCODE -ne 0) { Sair 'Não consegui entrar no PostgreSQL. Senha, usuário ou porta errados. Rode de novo.' }
  $existe = (& $psql -U $pgUser -h localhost -p $pgPorta -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname = 'controle_caixa'" 2>&1 | Out-String).Trim()
  if ($existe -ne '1') {
    & $psql -U $pgUser -h localhost -p $pgPorta -d postgres -c 'CREATE DATABASE controle_caixa' | Out-Null
    if ($LASTEXITCODE -ne 0) { Sair 'Não consegui criar o banco controle_caixa.' }
    Write-Host 'Banco controle_caixa criado.' -ForegroundColor Green
  } else {
    Write-Host 'Banco controle_caixa já existe.' -ForegroundColor Green
  }
  Remove-Item Env:PGPASSWORD

  # 4. Gmail (carteiro)
  Write-Host ''
  $smtpUser = Read-Host 'Gmail do carteiro [carteirobusiness15@gmail.com]'
  if (-not $smtpUser) { $smtpUser = 'carteirobusiness15@gmail.com' }
  $usar = Read-Host 'Já tem a senha de app do Gmail para colocar agora? (s/n) [n]'
  if ($usar -eq 's') {
    $smtpPass = (TextoDe (Read-Host 'Senha de app (16 letras)' -AsSecureString)) -replace '\s', ''
    $desligado = '0'
  } else {
    $smtpPass = ''
    $desligado = '1'
    Write-Host 'Ok: por enquanto os códigos vão aparecer na janela do servidor em vez de ir por e-mail.' -ForegroundColor Yellow
  }

  # 5. Segredo do login (gerado sozinho)
  $jwt = (node -e "console.log(require('crypto').randomBytes(48).toString('hex'))").Trim()
  $senhaUrl = [Uri]::EscapeDataString($pgSenha)

  $conteudo = @"
# Gerado pelo configurar.bat. Não envie este arquivo para ninguém.
PORTA=3000
DATABASE_URL=postgres://${pgUser}:${senhaUrl}@localhost:${pgPorta}/controle_caixa
JWT_SEGREDO=$jwt
JWT_VALIDADE=12h
SMTP_HOST=smtp.gmail.com
SMTP_PORT=587
SMTP_USER=$smtpUser
SMTP_PASS=$smtpPass
SMTP_FROM=Controle de Caixa <$smtpUser>
EMAIL_DESLIGADO=$desligado
MARGEM_PADRAO=20
"@
  [IO.File]::WriteAllText((Join-Path $PSScriptRoot '.env'), $conteudo, (New-Object Text.UTF8Encoding $false))
  Write-Host ''
  Write-Host 'Arquivo .env criado.' -ForegroundColor Green
}

# Arruma o modelo renomeado por engano
if ((Test-Path 'controle_caixa.env') -and -not (Test-Path '.env.example')) {
  Rename-Item 'controle_caixa.env' '.env.example'
}

# 6. Bibliotecas
Write-Host ''
Write-Host 'Instalando bibliotecas (pode levar 1 ou 2 minutos)...' -ForegroundColor Cyan
npm install
if ($LASTEXITCODE -ne 0) { Sair 'Falhou o npm install. Confira a internet e rode de novo.' }

# 7. Tabelas, perfis e primeiro Adm
Write-Host ''
Write-Host 'Preparando o banco e criando o primeiro Adm...' -ForegroundColor Cyan
npm run setup
if ($LASTEXITCODE -ne 0) { Sair 'Falhou o setup. Copie a mensagem acima e mande no chat (sem senhas).' }
Set-Content '.setup-feito' 'ok'

$ex = Read-Host 'Quer colocar os produtos de exemplo do esboço para testar? (s/n) [s]'
if ($ex -ne 'n') { npm run exemplo }

Write-Host ''
Write-Host 'Tudo pronto! Agora dê dois cliques em iniciar-servidor.bat' -ForegroundColor Green
Write-Host ''
Read-Host 'Aperte Enter para fechar'
