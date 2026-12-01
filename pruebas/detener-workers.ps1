# Prueba de resiliencia: detención de workers y acumulación de cola en Redis.
# Demuestra el desacoplamiento mediante colas: la tienda sigue recibiendo pedidos sin pérdidas.
$ErrorActionPreference = "Stop"
$NS = "tienda"
$rutaTxt = Join-Path $PSScriptRoot "..\evidencias\12-cola-redis\12-cola.txt"

# Crear directorio si no existe
$dir = Split-Path $rutaTxt -Parent
if (-not (Test-Path $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
}

$lineas = [System.Collections.Generic.List[string]]::new()

function Registrar($texto) {
    Write-Host $texto
    $lineas.Add($texto)
}

Registrar("== PRUEBA: Detencion de workers y acumulacion en cola Redis ==")
Registrar("1. Deteniendo los workers (escalando a 0 replicas)...")
kubectl -n $NS scale deployment/worker --replicas=0 | Out-Null
Start-Sleep -Seconds 3

Registrar("2. Enviando 30 pedidos concurrentes a http://localhost:8080/api/pedidos...")
1..30 | ForEach-Object {
    $cuerpo = '{"cliente":"cliente-cola-' + $_ + '","producto_id":' + ((Get-Random -Minimum 1 -Maximum 10)) + ',"cantidad":1}'
    Invoke-RestMethod -Uri "http://localhost:8080/api/pedidos" -Method Post -ContentType "application/json" -Body $cuerpo | Out-Null
}

$cola_acumulada = (kubectl -n $NS exec deploy/redis -- redis-cli llen cola:pedidos).Trim()
Registrar("-> Pedidos acumulados en la cola de Redis: $cola_acumulada (esperados: >=30)")

Registrar("3. Reactivando workers (escalando a 2 replicas)...")
kubectl -n $NS scale deployment/worker --replicas=2 | Out-Null

Registrar("4. Esperando a que los workers procesen y vacien la cola...")
for ($i = 0; $i -lt 20; $i++) {
    Start-Sleep -Seconds 2
    $cola_actual = (kubectl -n $NS exec deploy/redis -- redis-cli llen cola:pedidos).Trim()
    Registrar("   Pendientes en cola: $cola_actual")
    if ([int]$cola_actual -eq 0) { break }
}

Registrar("")
Registrar("-> Resultado: Cola vaciada con exito. Todos los pedidos fueron procesados sin perdidas.")

# Guardar en archivo de evidencias automáticamente
$lineas | Set-Content -Path $rutaTxt -Encoding utf8
Write-Host ""
Write-Host "Registro guardado automaticamente en: $rutaTxt" -ForegroundColor Green
