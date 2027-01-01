# Installs the server as a Windows service, tests it, and removes it again.
#
# Run it as administrator. It uses its own service name, folder and port, listens on this computer
# only, and changes no firewall rule. It refuses to run if the service or the folder exists already.
# The programs come from out\ and are made with:
#   tiko -O2 main/main.tiko -x out/sqlitening.exe
#   tiko -O2 tests/servicecheck.tiko -x out/servicecheck.exe
#
# -Rehearse: without administrator rights, runs the server in a console instead of as a service.
param( [switch] $Rehearse )

$ErrorActionPreference = 'Stop'
$name    = 'SQLiteningTest'
$port    = 51298
$repo    = Split-Path -Parent $PSScriptRoot
$out     = Join-Path $repo 'out'
$folder  = Join-Path $env:ProgramFiles $name
if ( $Rehearse ) { $folder = Join-Path $env:TEMP $name }
$report  = Join-Path $out 'service-test.log'
$exe     = Join-Path $folder 'sqlitening.exe'
$client  = Join-Path $folder 'servicecheck.exe'
$pw      = [guid]::NewGuid( ).ToString( )
$script:failed = 0
$console = $null

function Say( $text ) {
    Write-Host $text
    Add-Content -LiteralPath $report -Value $text -Encoding UTF8
}

function Check( $what, $ok, $detail ) {
    if ( $ok ) { Say "ok      $what" } else { $script:failed++; Say "FAILED  $what" }
    if ( $detail -and -not $ok ) { Say ( '        ' + ( "$detail".Trim( ) -replace "`r?`n", "`r`n        " ) ) }
}

function Start-Tool( $program, $arguments ) {
    $i = New-Object System.Diagnostics.ProcessStartInfo $program, $arguments
    $i.WorkingDirectory = $folder
    $i.UseShellExecute = $false
    $i.CreateNoWindow = $true
    $i.RedirectStandardOutput = $true
    $i.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start( $i )
    $p | Add-Member Out $p.StandardOutput.ReadToEndAsync( )
    $p | Add-Member Err $p.StandardError.ReadToEndAsync( )
    $p
}

function End-Tool( $p, $seconds = 60 ) {
    $done = $p.WaitForExit( $seconds * 1000 )
    if ( -not $done ) { $p.Kill( ); $p.WaitForExit( ) }
    $text = $p.Out.Result + $p.Err.Result
    if ( -not $done ) { $text += "(stopped after $seconds s)" }
    [pscustomobject] @{ Code = $p.ExitCode; Text = $text }
}

function Run( $arguments ) { End-Tool ( Start-Tool $exe $arguments ) }
function Work( $login )    { End-Tool ( Start-Tool $client "work $port $login" ) 20 }

function Set-Setting( $from, $to ) {
    # In place, so that the file keeps its rights.
    $file = Join-Path $folder 'sqlitening.toml'
    $text = [IO.File]::ReadAllText( $file )
    if ( $text -notmatch $from ) { throw "sqlitening.toml has no $from" }
    [IO.File]::WriteAllText( $file, ( $text -replace $from, $to ) )
}

function Wait-Until( $seconds, $test ) {
    for ( $i = 0; $i -lt $seconds * 5; $i++ ) {
        if ( & $test ) { return $true }
        Start-Sleep -Milliseconds 200
    }
    $false
}

# What the service wrote last to the event log. A filter with its name fails: the name is not registered.
function Event-Text {
    $e = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = $begun } -ErrorAction SilentlyContinue |
        Where-Object { $_.ProviderName -eq $name } | Select-Object -First 1
    if ( $e ) { ( $e.Properties | ForEach-Object { $_.Value } ) -join ' ' }
}

function Service-Info { Get-CimInstance Win32_Service -Filter "Name='$name'" }

# ---------------------------------------------------------------- before anything is changed

$isAdmin = ( [Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent( ) ).IsInRole( 'Administrators' )
if ( -not $isAdmin -and -not $Rehearse ) { Write-Host 'Run this as administrator.'; exit 1 }
foreach ( $f in 'sqlitening.exe', 'servicecheck.exe' ) {
    if ( -not ( Test-Path -LiteralPath ( Join-Path $out $f ) ) ) { Write-Host "out\$f is missing: see the top of this script."; exit 1 }
}
if ( Test-Path -LiteralPath $folder ) { Write-Host "$folder exists already. Nothing was changed."; exit 1 }
if ( Service-Info ) { Write-Host "A service $name exists already. Nothing was changed."; exit 1 }

Set-Content -LiteralPath $report -Value "Service test, $( Get-Date -Format s ), $( [Environment]::OSVersion.VersionString )" -Encoding UTF8
$begun = Get-Date
$login = "ann $pw server.pem"
$sid = $null

try {
    # ------------------------------------------------------------ as the guide says
    New-Item -ItemType Directory -Path $folder | Out-Null
    Copy-Item -LiteralPath ( Join-Path $out 'sqlitening.exe' ), ( Join-Path $out 'servicecheck.exe' ) -Destination $folder
    $r = Run 'init';                                Check 'init' ( $r.Code -eq 0 ) $r.Text
    Set-Setting '(?m)^port = \d+' "port = $port"
    Set-Setting '(?m)^createDatabases = false' 'createDatabases = true'
    $r = Run 'cert create';                         Check 'cert create' ( $r.Code -eq 0 ) $r.Text
    [IO.File]::WriteAllText( "$folder\pw.txt", $pw )
    $r = Run 'user add ann --role admin --password-file pw.txt'; Check 'user add' ( $r.Code -eq 0 ) $r.Text

    if ( $Rehearse ) {
        $console = Start-Tool $exe 'serve'
        Start-Sleep 1
    } else {
        $r = Run "service install --name $name";    Check 'service install' ( $r.Code -eq 0 ) $r.Text
        $s = Service-Info
        Check 'runs under its own account' ( $s.StartName -eq "NT SERVICE\$name" ) $s.StartName
        Check 'starts with Windows' ( $s.StartMode -eq 'Auto' ) $s.StartMode
        $sid = ( New-Object Security.Principal.NTAccount "NT SERVICE\$name" ).Translate( [Security.Principal.SecurityIdentifier] ).Value
        $t = Get-Date
        $r = Run "service start --name $name";      Check 'service start' ( $r.Code -eq 0 ) $r.Text
        Say "        after $( [int] ( ( Get-Date ) - $t ).TotalMilliseconds ) ms, state $( ( Service-Info ).State )"
    }

    # ------------------------------------------------------------ does it work
    $r = Run 'status';                              Check 'status' ( $r.Code -eq 0 ) $r.Text
    $r = Work '';                                   Check 'a client without encryption' ( $r.Text -match 'rows: 1' ) $r.Text
    $r = Work $login;                               Check 'a client with TLS and login (uses the key)' ( $r.Text -match 'rows: 2' ) $r.Text
    $r = Work 'ann wrong server.pem';               Check 'a wrong password is refused' ( $r.Text -match 'Access denied' ) $r.Text
    Check 'the log is written' ( ( Test-Path "$folder\logs\sqlitening.log" ) -and ( Get-Item "$folder\logs\sqlitening.log" ).Length -gt 0 )

    $held = Start-Tool $client "hold $port $login"
    $number = $null
    $null = Wait-Until 10 {
        $j = ( Run 'connections --json' ).Text | ConvertFrom-Json
        $script:number = ( $j | Where-Object { $_.user -eq 'ann' } | Select-Object -First 1 ).number
        $script:number
    }
    $number = $script:number
    $r = Run "kill $number";                        Check "kill $number" ( $number -and $r.Code -eq 0 ) $r.Text
    $r = End-Tool $held 30;                         Check 'the client notices it was ended' ( $r.Text -match 'ended: *-18' ) $r.Text

    # ------------------------------------------------------------ changes while it runs
    $r = Run 'cert create --force';                 Check 'a new certificate' ( $r.Code -eq 0 ) $r.Text
    $r = Run 'reload';                              Check 'reload' ( $r.Code -eq 0 ) $r.Text
    $r = Work $login;                               Check 'TLS with the new certificate' ( $r.Text -match 'rows: 3' ) $r.Text
    $r = Run 'user add bob --password-file pw.txt'; Check 'a second user' ( $r.Code -eq 0 ) $r.Text
    $r = Run 'reload'
    $r = Work "bob $pw server.pem";                 Check 'the second user can log in' ( $r.Text -match 'rows: 4' ) $r.Text

    if ( -not $Rehearse ) {
        # -------------------------------------------------------- only what it needs
        $rights = ( icacls.exe "$folder\server.key" ) -join "`n"
        Check 'users of this computer can not read the key' ( $rights -notmatch 'BUILTIN\\Users|Everyone|Authenticated Users' ) $rights
        Check 'the service may only read the key' ( $rights -match "NT SERVICE\\${name}:\(R\)" ) $rights
        $rights = ( icacls.exe $exe ) -join "`n"
        Check 'the service can not change its program' ( $rights -notmatch "NT SERVICE\\${name}:.*\((F|M|W)\)" ) $rights

        # -------------------------------------------------------- crash, stop, install again
        $old = ( Service-Info ).ProcessId
        Stop-Process -Id $old -Force
        $back = Wait-Until 20 { $n = Service-Info; $n.State -eq 'Running' -and $n.ProcessId -ne $old }
        Check 'it is started again after a crash' $back ( Service-Info ).State
        $r = Work $login;                           Check 'TLS after the crash' ( $r.Text -match 'rows: 5' ) $r.Text
        $r = Run "service install --name $name";    Check 'install a second time' ( $r.Code -eq 0 ) $r.Text
        Copy-Item -LiteralPath "$folder\sqlitening.toml" -Destination "$folder\other.toml"
        $r = Run "service install --name $name --config other.toml"
        $s = Service-Info
        Check 'install with other settings changes the service' ( $r.Code -eq 0 -and $s.PathName -like '*other.toml*' ) "$( $r.Text ) $( $s.PathName )"
        Check 'its account stays' ( $s.StartName -eq "NT SERVICE\$name" ) $s.StartName
        $r = Run "service install --name $name"
        Check 'and back' ( $r.Code -eq 0 -and ( Service-Info ).PathName -like '*sqlitening.toml*' ) $r.Text
        $r = Run 'service install --name EventLog'
        Check 'another program''s service is left alone' ( $r.Code -ne 0 -and $r.Text -match 'another service' ) $r.Text
        $r = Run "service stop --name $name";       Check 'service stop' ( $r.Code -eq 0 -and ( Service-Info ).State -eq 'Stopped' ) $r.Text

        # -------------------------------------------------------- a mistake in the settings
        Set-Setting '(?m)^port = ' 'prot = '
        $t = Get-Date
        $r = Run "service start --name $name";      Check 'a mistake in the settings: start says so' ( $r.Code -ne 0 ) $r.Text
        Say "        after $( [int] ( ( Get-Date ) - $t ).TotalSeconds ) s: $( $r.Text.Trim( ) )"
        Check 'the message says where to look' ( $r.Text -match 'event viewer' ) $r.Text
        $words = Event-Text
        Check 'the event log has the reason' ( $words -match 'prot is not a setting' ) "message: $words"
        Set-Setting '(?m)^prot = ' 'port = '
        $null = Wait-Until 40 { ( Service-Info ).State -eq 'Stopped' }

        # -------------------------------------------------------- a port that another program has
        $other = New-Object System.Net.Sockets.TcpListener ( [Net.IPAddress]::Loopback ), $port
        $other.ExclusiveAddressUse = $true
        $other.Start( )
        try { $r = Run "service start --name $name" } finally { $other.Stop( ) }
        Check 'a port in use: start says so' ( $r.Code -ne 0 -and $r.Text -match 'event viewer' ) $r.Text
        $words = Event-Text
        Check 'the event log has that reason too' ( $words -match "$port" ) "message: $words"
        $null = Wait-Until 40 { ( Service-Info ).State -eq 'Stopped' }
        $r = Run "service start --name $name";      Check 'it starts again when that is right' ( $r.Code -eq 0 ) $r.Text

        $r = Run "service remove --name $name";     Check 'service remove, while it runs' ( $r.Code -eq 0 ) $r.Text
        Check 'the service is gone' ( Wait-Until 10 { -not ( Service-Info ) } )
    }
}
catch {
    $script:failed++
    Say "FAILED  the script stopped: $( $_ | Out-String )"
}
finally {
    # ------------------------------------------------------------ remove what this script made
    if ( $console -and -not $console.HasExited ) { $console.Kill( ); $console.WaitForExit( ) }
    if ( -not $Rehearse -and ( Service-Info ) ) {
        Stop-Service -Name $name -Force -ErrorAction SilentlyContinue
        sc.exe delete $name | Out-Null
    }
    if ( Test-Path -LiteralPath "$folder\logs\sqlitening.log" ) {
        Copy-Item -LiteralPath "$folder\logs\sqlitening.log" -Destination ( Join-Path $out 'service-test-server.log' ) -Force
    }
    if ( $sid ) {
        # Windows may have made a profile for the service's account.
        # Windows can keep it in use after the service is gone.
        $made = Get-CimInstance Win32_UserProfile -Filter "SID='$sid'" -ErrorAction SilentlyContinue
        try { if ( $made ) { $made | Remove-CimInstance -ErrorAction Stop } }
        catch {
            Say "note    Windows still uses the profile it made for the service's account, $( $made.LocalPath )."
            Say "        After a restart of Windows an administrator can remove it with:"
            Say "        Get-CimInstance Win32_UserProfile -Filter `"SID='$sid'`" | Remove-CimInstance"
        }
    }
    Start-Sleep 1
    Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
    if ( Test-Path -LiteralPath $folder ) { Say "note    could not remove $folder" }
    if ( Service-Info ) { Say "note    the service $name is still there; remove it with: sc.exe delete $name" }
}
Say ''
if ( $script:failed ) { Say "$( $script:failed ) checks FAILED" } else { Say 'Every check passed.' }
Say "Report: $report"
exit $script:failed
