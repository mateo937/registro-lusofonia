# Puente de escaneo · Registro Oficina de la Lusofonía (MAECID)
# Permite que la plataforma web use el escáner conectado a este ordenador.
# Requiere NAPS2 (gratuito, https://www.naps2.com) instalado.
# Escucha solo en este ordenador (127.0.0.1:7777); nadie de fuera puede usarlo.

$ErrorActionPreference = 'Stop'
$puerto = 7777
$naps = @("$env:ProgramFiles\NAPS2\NAPS2.Console.exe", "${env:ProgramFiles(x86)}\NAPS2\NAPS2.Console.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $naps) { Write-Host 'No se encuentra NAPS2. Instálelo desde https://www.naps2.com'; exit 1 }

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$puerto/")
$listener.Start()
Write-Host "Puente de escaneo activo en http://127.0.0.1:$puerto"

function Responder($ctx, $codigo, $tipo, [byte[]]$datos) {
  $r = $ctx.Response
  $r.StatusCode = $codigo
  $r.Headers.Add('Access-Control-Allow-Origin', '*')
  $r.Headers.Add('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
  $r.Headers.Add('Access-Control-Allow-Headers', '*')
  $r.Headers.Add('Access-Control-Allow-Private-Network', 'true')
  $r.ContentType = $tipo
  if ($datos) { $r.ContentLength64 = $datos.Length; $r.OutputStream.Write($datos, 0, $datos.Length) }
  $r.OutputStream.Close()
}
function Texto($s) { [Text.Encoding]::UTF8.GetBytes($s) }

while ($listener.IsListening) {
  $ctx = $listener.GetContext()
  try {
    $req = $ctx.Request
    if ($req.HttpMethod -eq 'OPTIONS') { Responder $ctx 204 'text/plain' $null; continue }
    switch ($req.Url.AbsolutePath) {
      '/estado' {
        $disp = ''
        try { $disp = (& $naps --listdevices --driver wia 2>$null | Select-Object -First 1) } catch {}
        Responder $ctx 200 'application/json' (Texto ('{"ok":true,"escaner":"' + ($disp -replace '"', '') + '"}'))
      }
      '/escanear' {
        $dpi = if ($req.QueryString['dpi']) { $req.QueryString['dpi'] } else { '200' }
        $bits = if ($req.QueryString['color'] -eq 'color') { 'color' } elseif ($req.QueryString['color'] -eq 'bn') { 'bw' } else { 'gray' }
        $salida = Join-Path $env:TEMP ('escaneo_' + [guid]::NewGuid().ToString('N') + '.pdf')
        # Usa el perfil «Plataforma» si existe (configurado en NAPS2); si no, el primer escáner WIA
        $args1 = @('-o', $salida, '-p', 'Plataforma', '--force')
        & $naps @args1 2>$null
        if (-not (Test-Path $salida)) {
          $args2 = @('-o', $salida, '--noprofile', '--driver', 'wia', '--dpi', $dpi, '--bitdepth', $bits, '--force')
          & $naps @args2 2>&1 | Out-Null
        }
        if (Test-Path $salida) {
          $bytes = [IO.File]::ReadAllBytes($salida); Remove-Item $salida -Force
          Responder $ctx 200 'application/pdf' $bytes
        } else { Responder $ctx 500 'text/plain; charset=utf-8' (Texto 'No se pudo escanear. Compruebe que el escáner está encendido y con papel.') }
      }
      default { Responder $ctx 404 'text/plain' (Texto 'No encontrado') }
    }
  } catch { try { Responder $ctx 500 'text/plain; charset=utf-8' (Texto $_.Exception.Message) } catch {} }
}
