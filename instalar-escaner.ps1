# Instalacion (una sola vez) del puente del escaner - Registro de la Oficina de la Lusofonia
# Se ejecuta con: Windows + R  ->  pegar la orden que da la plataforma  ->  Intro
$ErrorActionPreference = 'Stop'
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Write-Host ''
  Write-Host '  Instalando el escaner para la plataforma de Registro...' -ForegroundColor Cyan
  $D = Join-Path $env:LOCALAPPDATA 'RegistroLusofonia'
  New-Item -ItemType Directory -Force -Path $D | Out-Null
  $ps = Join-Path $D 'puente-escaner.ps1'
  Invoke-WebRequest -UseBasicParsing 'https://mateo937.github.io/registro-lusofonia/puente-escaner.ps1' -OutFile $ps
  $vbsTxt = 'CreateObject("WScript.Shell").Run "powershell -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & "' + $ps + '" & """", 0, False'
  $vbs = Join-Path $D 'iniciar.vbs'
  Set-Content -Path $vbs -Value $vbsTxt -Encoding ASCII
  $startup = [Environment]::GetFolderPath('Startup')
  Copy-Item $vbs (Join-Path $startup 'Escaner Registro Lusofonia.vbs') -Force
  Start-Process -FilePath 'wscript.exe' -ArgumentList ('"' + $vbs + '"')
  Start-Sleep -Seconds 4
  $ok = $false
  try {
    $r = Invoke-WebRequest -UseBasicParsing -TimeoutSec 8 -Uri 'http://127.0.0.1:7777/estado' -Headers @{ Origin = 'https://mateo937.github.io' }
    $j = $r.Content | ConvertFrom-Json
    $ok = $true
    if ($j.escaneres.Count -gt 0) { Write-Host ('  Escaner detectado: ' + $j.escaneres[0].nombre) -ForegroundColor Green }
    else { Write-Host '  El puente funciona, pero Windows no ve ningun escaner. Encienda la impresora y compruebe que esta conectada.' -ForegroundColor Yellow }
  } catch { }
  Write-Host ''
  if ($ok) { Write-Host '  LISTO. Vuelva a la plataforma y pulse "Comprobar de nuevo".' -ForegroundColor Green }
  else { Write-Host '  Instalado. Si la plataforma no lo detecta, reinicie el ordenador.' -ForegroundColor Yellow }
  Write-Host '  Se pondra en marcha solo cada vez que encienda el ordenador.'
} catch {
  Write-Host ('  No se pudo instalar: ' + $_.Exception.Message) -ForegroundColor Red
}
Write-Host ''
Read-Host '  Pulse Intro para cerrar esta ventana'
