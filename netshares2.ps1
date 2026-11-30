# --- Configuración del Usuario ---
# Añade o quita los primeros 3 octetos de las redes que quieras escanear (terminados en punto)
$redes = @(
    "10.32.0.",
    "10.32.1.",
    "10.32.5.",
    "10.31.8.",
    "10.31.9.",
    "10.31.0."
)
$rangoInicio = 1
$rangoFin = 254

# Genera un nombre de archivo con fecha y hora para no sobrescribir reportes anteriores
$fecha = Get-Date -Format "yyyyMMdd_HHmm"
$csvPath = ".\Auditoria_Redes_$fecha.csv" 
# ---------------------------------

$resultados = @()
$ping = New-Object System.Net.NetworkInformation.Ping

Write-Host "`n[*] Iniciando escaneo en $($redes.Count) segmentos de red..." -ForegroundColor Magenta
Write-Host "[*] Esto puede tomar varios minutos dependiendo de la cantidad de redes..." -ForegroundColor DarkGray

# Bucle exterior que recorre cada red definida en la lista
foreach ($red in $redes) {
    Write-Host "`n==================================================" -ForegroundColor DarkYellow
    Write-Host "[*] Escaneando segmento: $red$rangoInicio al $red$rangoFin" -ForegroundColor Yellow
    Write-Host "==================================================" -ForegroundColor DarkYellow

    for ($i = $rangoInicio; $i -le $rangoFin; $i++) {
        $ip = "$red$i"
        
        try {
            # 1. Ping rápido (1000 ms)
            $respuestaPing = $ping.Send($ip, 1000)
            
            if ($respuestaPing.Status -eq 'Success') {
                Write-Host "`n[+] Host Activo: $ip" -ForegroundColor Cyan
                
                # 2. Intentar resolver el Hostname
                try {
                    $hostname = [System.Net.Dns]::GetHostEntry($ip).HostName
                } catch {
                    $hostname = "Desconocido"
                }

                # 3. Intentar resolver Grupo de Trabajo / Dominio mediante WMI
                try {
                    $dominio = (Get-CimInstance Win32_ComputerSystem -ComputerName $ip -ErrorAction Stop).Domain
                } catch {
                    $dominio = "Desconocido (Firewall/RPC bloqueado)"
                }

                Write-Host "    Hostname: $hostname | Grupo/Dominio: $dominio" -ForegroundColor DarkCyan

                # 4. Buscar carpetas compartidas (nivel raíz)
                $shares = net view \\$ip 2>$null | Where-Object { $_ -match "Disco|Disk" } | ForEach-Object {
                    if ($_ -match "^(.*?)\s+(?:Disco|Disk)") {
                        $matches[1].Trim() 
                    }
                } | Select-Object -Unique 

                if ($shares) {
                    Write-Host "    [!] Carpeta compartida detectada:" -ForegroundColor Yellow
                    
                    foreach ($share in $shares) {
                        # Ignorar recursos administrativos ocultos
                        if ($share -match "C\$|ADMIN\$|IPC\$") { continue }

                        $rutaUNC = "\\$ip\$share"
                        $accesible = $false
                        
                        # 5. Probar permisos de lectura
                        try {
                            if (Test-Path $rutaUNC -ErrorAction Stop) {
                                $accesible = $true
                                Write-Host "      -> $share (Accesible: SÍ)" -ForegroundColor Green
                            } else {
                                Write-Host "      -> $share (Accesible: NO)" -ForegroundColor Red
                            }
                        } catch {
                            Write-Host "      -> $share (Accesible: NO - Permisos denegados)" -ForegroundColor Red
                        }

                        $infoHost = [PSCustomObject]@{
                            Red              = $red + "0/24"
                            IP               = $ip
                            Hostname         = $hostname
                            Dominio_Grupo    = $dominio
                            Carpeta          = $share
                            RutaCompleta     = $rutaUNC
                            Acceso_Lectura   = if ($accesible) { "SI" } else { "NO" }
                        }
                        
                        $resultados += $infoHost

                        # Detiene la búsqueda en este equipo tras registrar la primera carpeta válida
                        break 
                    }
                } else {
                    Write-Host "    [-] No se detectaron carpetas compartidas públicas." -ForegroundColor Gray
                }
            } else {
                Write-Progress -Activity "Escaneando Red ($red`0/24)" -Status "IP $ip apagada o sin respuesta" -PercentComplete (($i / $rangoFin) * 100)
            }
        } catch {
            # Ignorar errores del objeto Ping
        }
    }
}

Write-Progress -Activity "Escaneando Red" -Completed

Write-Host "`n==================================================" -ForegroundColor White
Write-Host "              RESUMEN GLOBAL                      " -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor White

if ($resultados.Count -gt 0) {
    $equiposUnicos = ($resultados | Select-Object -Property IP -Unique).Count
    $carpetasAccesibles = ($resultados | Where-Object { $_.Acceso_Lectura -eq "SI" }).Count

    Write-Host "Redes escaneadas                : $($redes.Count)" -ForegroundColor White
    Write-Host "Total de equipos con compartidos: $equiposUnicos" -ForegroundColor Green
    Write-Host "Total de carpetas registradas   : $($resultados.Count)" -ForegroundColor Yellow
    Write-Host "Carpetas con acceso permitido   : $carpetasAccesibles" -ForegroundColor Red
    
    $resultados | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
    Write-Host "`n[+] Reporte consolidado guardado en: $csvPath" -ForegroundColor Cyan
} else {
    Write-Host "No se encontraron equipos con recursos compartidos en ninguna de las redes." -ForegroundColor Green
}
