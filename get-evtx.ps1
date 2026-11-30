# --- CONFIGURACIÓN ---
$Equipo = $env:COMPUTERNAME
$FechaUTC = (Get-Date).ToUniversalTime().ToString("yyyyMMdd_HHmmssZ")
$NombrePaquete = "DFIR_Logs_${Equipo}_${FechaUTC}"
$RutaTemp = Join-Path -Path "$env:SystemRoot\Temp" -ChildPath $NombrePaquete
$RutaZip = "$RutaTemp.zip"

New-Item -ItemType Directory -Force -Path $RutaTemp | Out-Null

$Logs = @(
    "Security",
    "Microsoft-Windows-PowerShell/Operational",
    "Windows PowerShell",
    "PowerShellCore/Operational",
    "Microsoft-Windows-Sysmon/Operational"
)

$Hashes = @()

foreach ($Log in $Logs) {
    $NombreArchivo = ($Log -replace '/', '%4') + ".evtx"
    $RutaSalida = Join-Path -Path $RutaTemp -ChildPath $NombreArchivo
    
    if (Get-WinEvent -ListLog $Log -ErrorAction SilentlyContinue) {
        wevtutil.exe epl "$Log" "$RutaSalida"
        
        if (Test-Path $RutaSalida) {
            $Hash = Get-FileHash -Path $RutaSalida -Algorithm SHA256
            $Hashes += [PSCustomObject]@{
                Archivo   = $NombreArchivo
                SHA256    = $Hash.Hash
                FechaUTC  = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss")
            }
        }
    }
}

# Guardar manifiesto de hashes de los .evtx individuales
$RutaHashes = Join-Path -Path $RutaTemp -ChildPath "hashes_evtx_sha256.csv"
$Hashes | Export-Csv -Path $RutaHashes -NoTypeInformation -Encoding UTF8

# Comprimir la carpeta temporal en un único ZIP para facilitar la extracción
Compress-Archive -Path "$RutaTemp\*" -DestinationPath $RutaZip -Force

# Calcular el hash del ZIP final para verificar integridad tras la descarga
$HashZip = (Get-FileHash -Path $RutaZip -Algorithm SHA256).Hash

# Eliminar la carpeta sin comprimir para dejar solo el ZIP listo para descargar
Remove-Item -Path $RutaTemp -Recurse -Force

Write-Host "Paquete listo para extraer: $RutaZip" -ForegroundColor Green
Write-Host "SHA-256 del ZIP: $HashZip" -ForegroundColor Cyan
