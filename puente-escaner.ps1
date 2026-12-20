# =====================================================================
#  Puente de escaner - Registro de la Oficina de la Lusofonia (MAECID)
#  Permite que la plataforma web use el escaner/impresora conectado a
#  este ordenador. Usa el servicio de escaneo de Windows (WIA): no hace
#  falta instalar ningun otro programa. Solo escucha en este equipo
#  (127.0.0.1:7777) y solo atiende a la plataforma de Registro.
# =====================================================================
$ErrorActionPreference = 'Stop'
$Port = 7777
$Version = '2.0'
$Permitidos = '^https://(mateo937\.github\.io|script\.google\.com|[a-z0-9-]+-script\.googleusercontent\.com)$'

# Si ya habia un puente abierto (version anterior), se le pide que se cierre
try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 2 "http://127.0.0.1:$Port/salir" | Out-Null; Start-Sleep -Seconds 1 } catch {}

function Get-Escaneres {
  $dm = New-Object -ComObject WIA.DeviceManager
  $l = @()
  foreach ($d in $dm.DeviceInfos) {
    if ($d.Type -eq 1) {
      $n = ''
      try { $n = $d.Properties.Item('Name').Value } catch { $n = 'Escaner' }
      $l += [pscustomobject]@{ id = $d.DeviceID; nombre = $n }
    }
  }
  return ,$l
}

function Set-Prop($props, [int]$id, $val) {
  foreach ($p in $props) { if ($p.PropertyID -eq $id) { try { $p.Value = $val } catch {} } }
}

function Invoke-Escaneo([string]$devId, [int]$dpi, [string]$color, [string]$origen) {
  $dm = New-Object -ComObject WIA.DeviceManager
  $info = $null
  foreach ($d in $dm.DeviceInfos) { if ($d.Type -eq 1 -and (-not $devId -or $d.DeviceID -eq $devId)) { $info = $d; break } }
  if (-not $info) { throw 'No se encuentra ningun escaner. Compruebe que la impresora esta encendida y conectada.' }
  $dev = $info.Connect()
  # 3088 = seleccion de origen: 1 alimentador, 2 cristal, 5 alimentador a doble cara
  switch ($origen) { 'alimentador' { Set-Prop $dev.Properties 3088 1 } 'doblecara' { Set-Prop $dev.Properties 3088 5 } default { Set-Prop $dev.Properties 3088 2 } }
  Set-Prop $dev.Properties 3096 1
  $item = $dev.Items.Item(1)
  $intent = switch ($color) { 'color' { 1 } 'bn' { 4 } default { 2 } }
  Set-Prop $item.Properties 6146 $intent     # color / grises / blanco y negro
  Set-Prop $item.Properties 6147 $dpi        # resolucion horizontal
  Set-Prop $item.Properties 6148 $dpi        # resolucion vertical
  $jpeg = '{B96B3CAE-0728-11D3-9D7B-0000F81EF32E}'
  $paginas = New-Object System.Collections.ArrayList
  while ($true) {
    try { $img = $item.Transfer($jpeg) }
    catch {
      if ($paginas.Count -gt 0) { break }
      if ($origen -ne 'cristal') { throw 'No hay papel en el alimentador o el escaner no responde.' }
      throw ('El escaner no responde: ' + $_.Exception.Message)
    }
    [void]$paginas.Add([Convert]::ToBase64String([byte[]]$img.FileData.BinaryData))
    if ($origen -eq 'cristal' -or $paginas.Count -ge 300) { break }
  }
  return ,$paginas
}

function Send-Http($stream, [string]$code, [string]$ctype, [byte[]]$body, [string]$origin) {
  $h = "HTTP/1.1 $code`r`nContent-Type: $ctype`r`nContent-Length: $($body.Length)`r`n"
  if ($origin) { $h += "Access-Control-Allow-Origin: $origin`r`nVary: Origin`r`n" }
  $h += "Access-Control-Allow-Methods: GET, POST, OPTIONS`r`nAccess-Control-Allow-Headers: *`r`nAccess-Control-Allow-Private-Network: true`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [Text.Encoding]::ASCII.GetBytes($h)
  $stream.Write($hb, 0, $hb.Length)
  if ($body.Length) { $stream.Write($body, 0, $body.Length) }
  $stream.Flush()
}
function Json($o) { return [Text.Encoding]::UTF8.GetBytes(($o | ConvertTo-Json -Depth 5 -Compress)) }

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()
$seguir = $true
while ($seguir) {
  $client = $listener.AcceptTcpClient()
  try {
    $client.ReceiveTimeout = 15000
    $stream = $client.GetStream()
    $reader = New-Object System.IO.StreamReader($stream, [Text.Encoding]::ASCII, $false, 8192, $true)
    $line = $reader.ReadLine()
    if (-not $line) { continue }
    $parts = $line.Split(' ')
    $method = $parts[0]; $url = $parts[1]
    $origin = ''
    while ($true) { $h = $reader.ReadLine(); if ($h -eq $null -or $h -eq '') { break }; if ($h -match '^Origin:\s*(.+)$') { $origin = $Matches[1].Trim() } }
    $okOrigin = ($origin -match $Permitidos)
    $path = $url.Split('?')[0]
    $q = @{}
    if ($url.Contains('?')) { foreach ($kv in $url.Split('?')[1].Split('&')) { $p = $kv.Split('='); if ($p.Count -eq 2) { $q[$p[0]] = [Uri]::UnescapeDataString($p[1]) } } }
    $allow = if ($okOrigin) { $origin } else { '' }

    if ($method -eq 'OPTIONS') { Send-Http $stream '204 No Content' 'text/plain' ([byte[]]@()) $allow; continue }
    if ($path -eq '/salir' -and -not $origin) { Send-Http $stream '200 OK' 'text/plain' ([Text.Encoding]::ASCII.GetBytes('adios')) ''; $seguir = $false; continue }
    if (-not $okOrigin) { Send-Http $stream '403 Forbidden' 'text/plain' ([Text.Encoding]::ASCII.GetBytes('Origen no permitido')) ''; continue }

    if ($path -eq '/estado') {
      $esc = @(); try { $esc = Get-Escaneres } catch {}
      Send-Http $stream '200 OK' 'application/json; charset=utf-8' (Json @{ ok = $true; version = $Version; escaneres = @($esc); escaner = $(if ($esc.Count) { $esc[0].nombre } else { '' }) }) $allow
    }
    elseif ($path -eq '/escanear') {
      $dpi = 200; if ($q.dpi) { $dpi = [int]$q.dpi }
      try {
        $pags = Invoke-Escaneo $q.id $dpi $q.color $q.origen
        $body = [Text.Encoding]::UTF8.GetBytes('{"ok":true,"paginas":["' + ($pags -join '","') + '"]}')
        Send-Http $stream '200 OK' 'application/json; charset=utf-8' $body $allow
      } catch {
        Send-Http $stream '200 OK' 'application/json; charset=utf-8' (Json @{ ok = $false; error = $_.Exception.Message }) $allow
      }
    }
    else { Send-Http $stream '404 Not Found' 'text/plain' ([Text.Encoding]::ASCII.GetBytes('?')) $allow }
  } catch {
  } finally { try { $client.Close() } catch {} }
}
$listener.Stop()
