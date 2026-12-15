# Opt-in Windows graphical benchmark; no admin, ETW, or installs.
[CmdletBinding()]
param(
    [string]$GodotExe,
    [string]$GitExe,
    [string]$BaselineRef = '1c5f23d889513f783a76210a2882559661aca308',
    [string]$CandidateRef = 'HEAD',
    [ValidateRange(1,10)][int]$SampleSeconds = 1,
    [switch]$CpuOnly,
    [switch]$CompareBackends,
    [switch]$CompareRenderThreads,
    [ValidateSet('Quick','Standard','Full','Data','Comms','Network','NetworkQuick','NetworkProfile','Software')][string]$SharedTier,
    [switch]$ReverseSharedOrder,
    [switch]$ProductionComms,
    [switch]$Representation,
    [switch]$RasterPrefix,
    [switch]$RasterActive,
    [switch]$BakedCandidate,
    [ValidateRange(60,600)][int]$RunTimeoutSeconds = 120,
    [ValidateRange(60,1800)][int]$ImportTimeoutSeconds = 600
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (([int][bool]$Representation + [int][bool]$RasterPrefix + [int][bool]$RasterActive) -gt 1) { throw 'Choose one research comparison.' }
$researchMode = $Representation -or $RasterPrefix -or $RasterActive
if ($researchMode) { $ProductionComms = $true }
if ($SharedTier -and ($CompareBackends -or $CompareRenderThreads)) { throw 'SharedTier is separate from the COMMS diagnostics.' }
if ($ReverseSharedOrder -and -not $SharedTier) { throw 'ReverseSharedOrder requires SharedTier.' }
if ($BakedCandidate -and -not $SharedTier) { throw 'BakedCandidate requires SharedTier.' }
$commsSingle = $SharedTier -in @('Comms','Network','NetworkQuick','NetworkProfile') -and -not $PSBoundParameters.ContainsKey('BaselineRef')
if ($ProductionComms -and ($SharedTier -ne 'Comms' -or -not $commsSingle)) { throw 'ProductionComms requires single-revision SharedTier Comms (no BaselineRef).' }
if ($commsSingle -and $ReverseSharedOrder) { throw 'ReverseSharedOrder requires a COMMS baseline.' }
if ($SharedTier) {
    if ($SharedTier -in @('Data','Comms','Network','NetworkQuick','NetworkProfile','Software') -and $BakedCandidate) { throw 'Data and Comms request production baked shell on both revisions; do not use BakedCandidate.' }
    if (-not $PSBoundParameters.ContainsKey('BaselineRef')) { $BaselineRef = if ($SharedTier -eq 'Software') { '597d3ac650521d5d7808495a004485090319b83f' } elseif ($SharedTier -eq 'Data') { '5e46531607ad67c095cbc6894811e629085dbae0' } elseif ($BakedCandidate) { 'b8677c1d03825911612b38624a0f21fd0bf5a8b7' } else { 'c0be50da60813e002459edc131d55aa5c518aafe' } }
    if ($RasterActive -and -not $PSBoundParameters.ContainsKey('RunTimeoutSeconds')) { $RunTimeoutSeconds = 240 }
    elseif (-not $PSBoundParameters.ContainsKey('RunTimeoutSeconds')) { $RunTimeoutSeconds = switch ($SharedTier) { Quick { 90 } Standard { 240 } Full { 600 } Data { 240 } Comms { 180 } Network { 300 } NetworkQuick { 120 } NetworkProfile { 120 } Software { 120 } } }
}
if ($CompareRenderThreads -and ($CompareBackends -or $PSBoundParameters.ContainsKey('BaselineRef'))) {
    throw '-CompareRenderThreads uses CandidateRef for both modes; do not combine with CompareBackends or BaselineRef.'
}
if ($env:OS -ne 'Windows_NT') { throw 'Requires an interactive Windows desktop.' }
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
# GitHub Desktop bundles Git but does not normally put it on PATH.
if (-not $GitExe) {
    $command = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { $GitExe = $command.Source }
}
if (-not $GitExe -and $env:LOCALAPPDATA) {
    $desktopRoot = Join-Path $env:LOCALAPPDATA 'GitHubDesktop'
    $bundled = @(Get-ChildItem -LiteralPath $desktopRoot -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTimeUtc -Descending |
        ForEach-Object { Join-Path $_.FullName 'resources\app\git\cmd\git.exe' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    if ($bundled.Count) { $GitExe = $bundled[0] }
}
if (-not $GitExe) { throw 'Git not found on PATH or in GitHub Desktop. Specify -GitExe with the full executable path.' }
$GitExe = (Resolve-Path -LiteralPath $GitExe).Path
Write-Host "Using Git: $GitExe"
function Invoke-Git([string[]]$Arguments) {
    $out = & $GitExe -C $repoRoot @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments -join ' ')" }
    return $out
}
function UnixNow { return ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0) }
if (-not $GodotExe) {
    $paths = @(Get-Process -Name 'Godot*' -ErrorAction SilentlyContinue |
        ForEach-Object { try { $_.Path } catch {} } | Where-Object { $_ } | Sort-Object -Unique)
    if ($paths.Count -eq 1) { $GodotExe = $paths[0] }
    else {
        $command = Get-Command godot.exe -ErrorAction SilentlyContinue
        if ($command) { $GodotExe = $command.Source }
    }
}
if (-not $GodotExe) { throw 'Specify -GodotExe with the full path to your Godot editor executable, or leave exactly one Godot editor open.' }
$GodotExe = (Resolve-Path -LiteralPath $GodotExe).Path
if ($GodotExe -match '_console\.exe$') {
    $GodotExe = $GodotExe -replace '_console\.exe$','.exe'
    if (-not (Test-Path -LiteralPath $GodotExe)) { throw 'Specify the non-console Godot executable.' }
}
if (@(Invoke-Git @('status','--porcelain','--untracked-files=no')).Count) {
    Write-Warning 'Tracked local changes are NOT tested; only committed revisions are used.'
}
# The default diagnostic commit may not yet be present in a Desktop clone.
# Fetch only that branch when the pinned default is missing; never checkout it.
if (-not $CompareRenderThreads -and $BaselineRef -eq '1c5f23d889513f783a76210a2882559661aca308') {
    $null = & $GitExe -C $repoRoot rev-parse --quiet --verify "$BaselineRef^{commit}"
    if ($LASTEXITCODE -ne 0) {
        Write-Host 'Fetching the pinned main diagnostic baseline from origin.'
        $null = Invoke-Git @('fetch','--no-tags','origin','diagnostics/comms-render-timing-main')
    }
}
$candidate = [string](Invoke-Git @('rev-parse','--verify',"$CandidateRef^{commit}"))
$baseline = if ($CompareRenderThreads -or $commsSingle) { $candidate } else { [string](Invoke-Git @('rev-parse','--verify',"$BaselineRef^{commit}")) }
if (-not $CompareRenderThreads -and -not $commsSingle -and $baseline -eq $candidate) { throw 'Baseline and candidate resolve to the same revision.' }
$runId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ') + '-' + $PID
$tempRoot = Join-Path ([IO.Path]::GetTempPath()) "meridian-render-$runId"
$outputDir = Join-Path $repoRoot 'benchmarks\results'
$scene = if ($SharedTier) { 'res://tests/shared_graphics_compare.tscn' } else { 'res://tests/comms_etw_capture.tscn' }
$expectedProtocol = if ($RasterActive) { 'comms-active-prefix-v1' } elseif ($RasterPrefix) { 'comms-opaque-prefix-v1' } elseif ($Representation) { 'comms-representation-v1' } elseif ($ProductionComms) { 'comms-production-screen-v1' } elseif ($SharedTier) { 'shared-shell-compare-v1' } else { 'comms-etw-frozen-v1' }
$sharedFixtureHashes = [ordered]@{}
$worktrees = [System.Collections.Generic.List[string]]::new()
$results = [System.Collections.Generic.List[object]]::new()
$logical = [Environment]::ProcessorCount
$null = New-Item -ItemType Directory -Path $tempRoot,$outputDir -Force
$gpuClass = 'Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine'
$gpuSupported = $false
$gpuProbeError = $null
$gpuSource = 'none'
$gpuCounterPath = '\GPU Engine(*)\Utilization Percentage'
if (-not $CpuOnly -and -not $CompareRenderThreads -and -not $SharedTier) {
    # Probe outside the measured interval. CIM cold initialization on slow
    # systems can take much longer than a steady query.
    try {
        $null = Get-CimClass -ClassName $gpuClass -OperationTimeoutSec 15
        $gpuSupported = $true
        $gpuSource = 'cim'
    } catch {
        $gpuProbeError = $_.Exception.Message
        Write-Host 'CIM GPU discovery failed; trying the Windows performance counter directly.'
        try {
            $null = Get-Counter -Counter $gpuCounterPath -MaxSamples 1
            $gpuSupported = $true
            $gpuSource = 'pdh'
        } catch {
            $gpuProbeError += '; PDH: ' + $_.Exception.Message
        }
    }
}
if ($SharedTier) { Write-Host 'Shared-shell control: no in-run CPU/GPU sampling.' }
elseif ($CompareRenderThreads) { Write-Host 'G8 mode-only comparison: CPU/GPU sampling and GPU counter discovery disabled.' }
elseif (-not $gpuSupported) { Write-Warning 'GPU engine counter probe unsuccessful or disabled; CPU sampling will still run.' }
else { Write-Host "GPU counter source: $gpuSource" }

# Start-Process -RedirectStandard* -PassThru has a documented Windows
# PowerShell exit-code defect (#5421). Own the native .NET process handle.
# Godot's --log-file provides engine diagnostics without redirected handles.
function Start-OwnedProcess([string]$Executable,[string]$Arguments,[string]$Directory) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Executable
    $info.Arguments = $Arguments
    $info.WorkingDirectory = $Directory
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $info
    try {
        if (-not $process.Start()) { throw "Unable to start $Executable" }
        $null = $process.Handle
        return $process
    } catch { $process.Dispose(); throw }
}
function New-GodotProcess([string]$Project,[string]$Arguments,[string]$LogName) {
    $argLine = '--path "' + $Project + '" --log-file "' + (Join-Path $tempRoot "$LogName.godot.log") + '" ' + $Arguments
    return Start-OwnedProcess $GodotExe $argLine $Project
}
function Stop-OwnedProcess($Process) {
    if ($null -ne $Process) {
        try {
            if (-not $Process.HasExited) {
                $null = $Process.CloseMainWindow()
                if (-not $Process.WaitForExit(3000)) { $Process.Kill(); $null = $Process.WaitForExit(5000) }
            }
        } finally { $Process.Dispose() }
    }
}
# Worktree removal can be slow or block on locked files / AV / Git helpers.
# Save evidence before cleanup; do not invoke unbounded Git in finally.
function Remove-OwnedWorktree([string]$Tree) {
    $child = $null
    Write-Host "Cleaning temporary worktree: $Tree"
    try {
        $argsLine = '-C "' + $repoRoot + '" worktree remove --force "' + $Tree + '"'
        $child = Start-OwnedProcess $GitExe $argsLine $repoRoot
        if (-not $child.WaitForExit(20000)) {
            Write-Warning "Cleanup timed out; temporary worktree retained: $Tree"
            return $false
        }
        if ($child.ExitCode -ne 0) {
            Write-Warning "Cleanup failed (exit $($child.ExitCode)): $Tree"
            return $false
        }
        return $true
    } catch {
        Write-Warning "Cleanup failed: $Tree ($($_.Exception.Message))"
        return $false
    } finally { Stop-OwnedProcess $child }
}
function Import-Project([string]$Project,[string]$Label) {
    $process = $null
    try {
        $process = New-GodotProcess $Project '--headless --editor --import' "$Label-import"
        if (-not $process.WaitForExit($ImportTimeoutSeconds * 1000)) { throw "Import timeout ($Label)." }
        $process.WaitForExit()
        $exit = $process.ExitCode
        if ($exit -ne 0) { throw "Import failed ($Label): exit $exit." }
        $log = Join-Path $tempRoot "$Label-import.godot.log"
        if (-not (Test-Path -LiteralPath $log -PathType Leaf)) { throw "Import did not produce its Godot log ($Label)." }
        if (-not (Test-Path -LiteralPath (Join-Path $Project '.godot') -PathType Container)) { throw "Import did not produce project cache ($Label)." }
        $logs = @(Get-ChildItem -LiteralPath $tempRoot -Filter "$Label-import.*.log" -File)
        if (@($logs | Select-String -Pattern '(^|\s)(SCRIPT ERROR|ERROR):').Count) { throw "Godot reported import errors ($Label); inspect local logs." }
    } finally { Stop-OwnedProcess $process }
}
function Read-Cpu($Process) {
    $Process.Refresh()
    $threads = @{}
    $processMs = [double]$Process.TotalProcessorTime.TotalMilliseconds
    foreach ($thread in $Process.Threads) {
        try {
            $key = "$($thread.Id):$($thread.StartTime.ToUniversalTime().Ticks)"
            $threads[$key] = [double]$thread.TotalProcessorTime.TotalMilliseconds
        } catch { } # inaccessible/exited thread is not a zero observation
    }
    return @{ unix=(UnixNow); tick=[Diagnostics.Stopwatch]::GetTimestamp(); cpu_ms=$processMs; threads=$threads }
}
function Read-Gpu([int]$GamePid) {
    $start = UnixNow
    if (-not $gpuSupported) { return @{start_unix=$start; end_unix=$start; available=$false; instances=@(); error='GPU counter class unavailable'} }
    try {
        if ($gpuSource -eq 'pdh') {
            $rows = @((Get-Counter -Counter $gpuCounterPath -MaxSamples 1).CounterSamples |
                Where-Object { $_.InstanceName -match "^pid_$($GamePid)_" -and $_.Status -eq 0 -and
                    -not [double]::IsNaN($_.CookedValue) -and -not [double]::IsInfinity($_.CookedValue) -and $_.CookedValue -ge 0 } |
                ForEach-Object { @{name=[string]$_.InstanceName; utilization_percent=[double]$_.CookedValue} })
        } else {
            $rows = @(Get-CimInstance -ClassName $gpuClass -Filter "Name LIKE 'pid_$($GamePid)_%'" -OperationTimeoutSec 3 |
                Where-Object { $_.Name -match "^pid_$($GamePid)_" } |
                ForEach-Object { @{name=[string]$_.Name; utilization_percent=[double]$_.UtilizationPercentage} })
        }
        return @{start_unix=$start; end_unix=(UnixNow); available=($rows.Count -gt 0); instances=$rows; error=$null}
    } catch { return @{start_unix=$start; end_unix=(UnixNow); available=$false; instances=@(); error=$_.Exception.Message} }
}
function Read-Interval($Previous,$Current,$Process) {
    $elapsedMs = ($Current.tick - $Previous.tick) * 1000.0 / [Diagnostics.Stopwatch]::Frequency
    if ($elapsedMs -le 0 -or $Current.cpu_ms -lt $Previous.cpu_ms) { return $null }
    $threadRows = @(foreach ($key in $Current.threads.Keys) {
        if ($Previous.threads.ContainsKey($key)) {
            $delta = $Current.threads[$key] - $Previous.threads[$key]
            if ($delta -ge 0) { @{thread_key=$key; cpu_ms=$delta; one_core_percent=(100.0*$delta/$elapsedMs)} }
        }
    })
    $deltaMs = $Current.cpu_ms - $Previous.cpu_ms
    return @{
        start_unix=$Previous.unix; end_unix=$Current.unix; duration_ms=$elapsedMs
        process_cpu_ms=$deltaMs; process_one_core_percent=(100.0*$deltaMs/$elapsedMs)
        process_machine_percent=(100.0*$deltaMs/$elapsedMs/$logical)
        threads=$threadRows; gpu=(Read-Gpu $Process.Id)
    }
}
function Find-Report([string]$Folder,[int]$GamePid,[double]$Launched,[string]$Protocol = 'comms-etw-frozen-v1') {
    foreach ($file in @(Get-ChildItem -LiteralPath $Folder -Filter "profile_*_$($GamePid)_*.json" -File -ErrorAction SilentlyContinue)) {
        if ($file.LastWriteTimeUtc -lt [DateTimeOffset]::FromUnixTimeMilliseconds([long]($Launched*1000)).UtcDateTime.AddSeconds(-1)) { continue }
        $txt = [IO.Path]::ChangeExtension($file.FullName,'.txt')
        if (-not (Test-Path -LiteralPath $txt)) { continue }
        try {
            $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
            if ($data.protocol -ne $Protocol -or $data.process_id -ne $GamePid) { continue }
            $handle = [IO.File]::Open($txt,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)
            try { if ($handle.Length -eq 0) { continue } } finally { $handle.Dispose() }
            return @{file=$file.FullName; txt=$txt; data=$data}
        } catch { } # wait for both report files to finish writing
    }
    return $null
}
function Assert-Report($Report,[string]$Revision) {
    $data = $Report.data
    if ($data.revision -ne $Revision -or $data.interrupted -or $data.error -or @($data.comparisons).Count -ne 1) {
        throw "Unexpected/incomplete benchmark report: $($Report.file). Error: $($data.error)"
    }
    $row = $data.comparisons[0]
    if ((-not $row.frozen) -or $row.viewport_timing -or $row.advanced_seconds -ne 0 -or $row.publications -ne 0 -or
        $row.wall_us -lt 30000000 -or $row.sample_end_unix_seconds -le $row.sample_start_unix_seconds -or
        $data.max_fps -ne 0 -or $data.vsync_actual -ne 0 -or $data.embedded) {
        throw "Unexpected workload, timing or display settings: $($Report.file)"
    }
    return $row
}
# Mirror the scene's exact plan; validate independently, including order.
function Get-SharedPlan([string]$Tier) {
    if ($Tier -eq 'Software') {
        foreach ($r in @(@('idle',1,1),@('stage',1,1),@('stage',5,1),@('idle',1,2))) {
            @{page='data_software';workload=$r[0];frozen=$false;rate=$r[1];repeat=$r[2]}
        }
        return
    }
    if ($Tier -in @('Network','NetworkQuick','NetworkProfile')) {
        $rows = @(
            @('idle',$false,1,''), @('idle',$true,1,''),
            @('reconstructed',$false,1,''), @('reconstructed',$false,5,''), @('reconstructed',$true,1,''),
            @('orbital',$false,1,''), @('build',$false,1,''),
            @('traffic',$false,1,''), @('traffic',$false,5,''),
            @('pan',$false,1,''), @('pan',$true,1,''), @('activity',$false,1,''),
            @('reconstructed',$true,1,'fascia'), @('reconstructed',$true,1,'annunciators'),
            @('reconstructed',$true,1,'ground_marks'), @('reconstructed',$true,1,'routes'),
            @('reconstructed',$true,1,'registers'), @('reconstructed',$true,1,'minimap'),
            @('reconstructed',$true,1,'terrain'), @('orbital',$false,1,'orbitals'),
            @('traffic',$false,1,'traffic'), @('reconstructed',$true,1,'')
        )
        # Select existing full-plan indices so repeat identity is retained.
        $indices = if ($Tier -eq 'NetworkProfile') { @(0,2,3) } elseif ($Tier -eq 'NetworkQuick') { @(0,2,3,4,10,21) } else { @(0..($rows.Count-1)) }
        foreach ($i in $indices) {
            $r=$rows[$i]
            @{page='network';workload=$r[0];frozen=$r[1];rate=$r[2];omit=$r[3];repeat=$(if ($i -eq 21) {2} else {1})}
        }
        return
    }
    $pages = if ($Tier -eq 'Comms') { @('home','communications','equipment','sat_ctrl_01','sat_ctrl_02','hf_link','vhf_link','sat_data_01','sat_data_02','catalogue','network','remote_node') } elseif ($Tier -eq 'Data') { @('data_dashboard','data_browser','data_reader') } elseif ($Tier -eq 'Quick') { @('home','communications','logistics_service') } else { @('home','data','electrical','communications','logistics','logistics_service') }
    $modes = @(@{frozen=$false;rate=1},@{frozen=$true;rate=1})
    if ($Tier -eq 'Comms') { $modes = @(@{frozen=$false;rate=1}) }
    if ($Tier -in @('Full','Data')) { $modes += @{frozen=$false;rate=5} }
    $passes = if ($Tier -in @('Quick','Comms')) { 1 } else { 2 }
    for ($rep=0; $rep -lt $passes; $rep++) {
        for ($i=0; $i -lt $pages.Count; $i++) {
            $page = $pages[$(if ($rep -eq 0) { $i } else { $pages.Count-1-$i })]
            for ($j=0; $j -lt $modes.Count; $j++) {
                $m = $modes[$(if ($rep -eq 0) { $j } else { $modes.Count-1-$j })]
                $spec = @{page=$page;frozen=$m.frozen;rate=$m.rate;repeat=$rep+1}
                if ($Tier -eq 'Comms') { $spec.sample_us = if ($page -eq 'home') { 5000000 } else { 4000000 } }
                $spec
            }
        }
    }
}
function Assert-SharedReport($Report,[string]$Revision,[string]$Tier,[string]$Skin = '',[bool]$Production = $false) {
    $protocol = if ($Production) { 'comms-production-screen-v1' } else { 'shared-shell-compare-v1' }
    if ($Production -and $Tier -ne 'Comms') { throw 'Production validation requires COMMS tier.' }
    $d = $Report.data
    $plan = @(Get-SharedPlan $Tier)
    $sample = switch ($Tier) { Quick { 3000000 } Standard { 5000000 } Full { 10000000 } Data { 5000000 } Comms { 4000000 } Network { 5000000 } NetworkQuick { 5000000 } NetworkProfile { 10000000 } Software { 8000000 } }
    $warmup = if ($Tier -eq 'Full') { 2000000 } else { 1000000 }
    if ($d.protocol -ne $protocol -or $d.shared_tier -ne $Tier.ToLowerInvariant() -or
        $d.revision -ne $Revision -or $d.interrupted -or $d.error -or $d.max_fps -ne 0 -or $d.vsync_actual -ne 0 -or $d.embedded -or
        $d.fixture.sample_us -ne $sample -or $d.fixture.warmup_us -ne $warmup -or $d.fixture.case_count -ne $plan.Count -or @($d.comparisons).Count -ne $plan.Count) {
        throw "Unexpected shared-shell report/fixture: $($Report.file)"
    }
    if ($Tier -eq 'NetworkProfile' -and -not $d.instrumented) { throw 'NETWORK profile was not instrumented.' }
    if ($Tier -eq 'Comms' -and $d.fixture.home_sample_us -ne 5000000) { throw 'COMMS HOME reference duration mismatch.' }
    if ($Tier -eq 'Data' -and ($d.fixture.archive_records -ne 35 -or $d.fixture.archive_generated -ne 8 -or $d.fixture.archive_authored -ne 27)) { throw 'DATA archive fixture count mismatch.' }
    for ($i=0; $i -lt $plan.Count; $i++) {
        $r = $d.comparisons[$i]; $p = $plan[$i]
        $caseSample = if ($Tier -eq 'Comms') { $p.sample_us } else { $sample }
        if ($r.page -ne $p.page -or $r.frozen -ne $p.frozen -or $r.rate -ne $p.rate -or $r.repeat -ne $p.repeat -or
            $r.wall_us -lt $caseSample -or $r.frames -le 0 -or $r.canvas_samples -le 0 -or
            $r.sample_end_unix_seconds -le $r.sample_start_unix_seconds -or @($r.shell_geometry.buttons).Count -ne 10) {
            throw "Unexpected shared-shell workload at case $i"
        }
        if ($Tier -eq 'Comms') {
            if ($r.sample_us -ne $caseSample) { throw "Incorrect COMMS sample duration at case $i" }
            $expectedPage = $p.page; $expectedTarget = ''
            switch -Wildcard ($p.page) {
                'sat_ctrl_*' { $expectedPage = 'satellite'; $expectedTarget = 'SAT-' + $p.page.Substring($p.page.Length-2) }
                'sat_data_*' { $expectedPage = 'satellite_data'; $expectedTarget = 'SAT-' + $p.page.Substring($p.page.Length-2) }
                'hf_link' { $expectedTarget = 'HF-01' }
                'vhf_link' { $expectedTarget = 'VHF-01' }
                'catalogue' { $expectedTarget = 'LEO-017' }
                'network' { $expectedTarget = 'MERIDIAN' }
                'remote_node' { $expectedTarget = 'RLY-01' }
            }
            if ($r.comms_context.page -ne $expectedPage -or $r.comms_context.target -ne $expectedTarget) { throw "Incorrect COMMS context at case $i" }
        }
        if ($Tier -in @('Network','NetworkQuick','NetworkProfile')) {
            if ($r.workload -ne $p.workload -or $r.omit -ne $p.omit -or $r.entry_prepare_us -lt 0 -or $r.entry_first_process_us -lt 0) { throw "NETWORK workload mismatch at case $i" }
            foreach ($context in @($r.network_start,$r.network_end)) {
                if ($null -eq $context -or $context.known_edges -le 0 -or $context.map_size -ne $r.network_start.map_size) { throw "NETWORK context missing/changed at case $i" }
                foreach ($role in @('fascia','annunciators','ground_marks','routes','registers','minimap','terrain','orbitals','traffic')) {
                    if ([bool]$context.omissions.$role -ne ($role -eq $p.omit)) { throw "NETWORK omission mismatch at case $i / $role" }
                }
                if ($p.workload -in @('reconstructed','pan') -and $context.configured_edges -lt 4) { throw "NETWORK reconstruction missing at case $i" }
                if ($p.workload -eq 'build' -and $context.draft_hops -ne 2) { throw "NETWORK draft missing at case $i" }
                if ($p.workload -eq 'orbital' -and -not $context.coverage) { throw "NETWORK coverage missing at case $i" }
                if ($p.workload -eq 'activity' -and -not $context.activity) { throw "NETWORK ACTIVITY missing at case $i" }
            }
            if ($p.workload -eq 'pan' -and ($r.pan_steps -le 0 -or $r.pan_span -le 0)) { throw "NETWORK pan not exercised at case $i" }
            if ($Tier -eq 'NetworkProfile') {
                if ($r.profile.steps.count -ne $r.advanced_seconds -or @($r.profile.scopes).Count -eq 0) { throw "NETWORK profile step/scope mismatch at case $i" }
                $publication = @($r.profile.scopes | Where-Object { $_.scope -eq 'session.readings_publication' })
                if ($publication.Count -ne 1 -or $publication[0].calls -ne $r.publications) { throw "NETWORK profile publication mismatch at case $i" }
            }
        }
        if ($Tier -eq 'Software') {
            if ($r.workload -ne $p.workload -or $d.fixture.software_packages -ne 18 -or $d.fixture.software_source -ne 'sample.bank.rcb.v1') { throw "SOFTWARE fixture mismatch at case $i" }
            foreach ($context in @($r.software_start,$r.software_end)) {
                if ($context.selection -ne $d.fixture.software_source -or $context.slots -ne 10 -or $context.packages -ne 18) { throw "SOFTWARE context mismatch at case $i" }
                if ($p.workload -eq 'stage' -and ($context.ram_id -ne $d.fixture.software_source -or -not $context.busy)) { throw "SOFTWARE active copy missing at case $i" }
                if ($p.workload -eq 'idle' -and $context.ram_id) { throw "Unexpected SOFTWARE RAM at case $i" }
            }
            if ($p.workload -eq 'stage' -and ($r.cycles -lt 1 -or $r.active_frames -lt 0.9*$r.frames)) { throw "SOFTWARE animation not exercised at case $i" }
        }
        if ($Tier -eq 'Data') {
            $context = $r.data_context
            $expectedCategory = switch ($p.page) { data_dashboard { '' } data_browser { 'CORRESPONDENCE' } data_reader { 'DOCUMENTS' } }
            $expectedSelection = switch ($p.page) { data_dashboard { '' } data_browser { 'narrative.entertainment.01.v1' } data_reader { 'narrative.sentryguns.entry.v1' } }
            $expectedViewer = if ($p.page -eq 'data_reader') { $expectedSelection } else { '' }
            if ($context.archive_records -ne 35 -or $context.generated -ne 8 -or $context.category -ne $expectedCategory -or $context.library_id -ne $expectedSelection -or $context.viewer_id -ne $expectedViewer) {
                throw "Incorrect DATA context at case $i"
            }
        }
        if ($Production) {
            foreach ($coverage in @($r.production_start,$r.production_end)) {
                if (-not $coverage.valid -or $coverage.shell.baked -ne 12 -or $coverage.shell.total -ne 12) { throw "Production shell coverage mismatch at case $i" }
                if ($r.page -eq 'communications' -and ($coverage.comms.baked -ne 20 -or $coverage.comms.total -ne 20 -or -not $coverage.compact.valid)) { throw "Production COMMS coverage mismatch at case $i" }
                if ($r.page -like 'sat_ctrl_*' -and ($coverage.sat.total -le 0 -or $coverage.sat.baked -ne $coverage.sat.total)) { throw "Production SAT coverage mismatch at case $i" }
            }
        }
        if ($Skin) {
            foreach ($geometry in @($r.shell_geometry,$r.shell_geometry_end)) {
                if (@($geometry.buttons).Count -ne 10 -or @($geometry.compact).Count -ne 2) { throw "Missing skin coverage at case $i" }
                foreach ($button in @($geometry.buttons) + @($geometry.compact)) {
                    if ($button.skin -ne $Skin) { throw "Expected $Skin skin at case $i; observed $($button.skin)" }
                }
            }
        }
        if (($r.frozen -and ($r.advanced_seconds -ne 0 -or $r.publications -ne 0)) -or
            (-not $r.frozen -and ($r.advanced_seconds -le 0 -or $r.publications -le 0))) { throw "Invalid advancement at case $i" }
    }
    return $d.comparisons
}
# Independent acceptance of the same-revision representation experiment.
function Assert-RepresentationReport($Report,[string]$Revision) {
    $d = $Report.data
    $plan = @('live','A','F','G','S','S','G','F','A')
    if ($d.protocol -ne 'comms-representation-v1' -or $d.revision -ne $Revision -or
        $d.interrupted -or $d.error -or $d.max_fps -ne 0 -or $d.vsync_actual -ne 0 -or $d.embedded -or
        $d.fps_overlay -or $d.palette -ne 'amber' -or $d.window_size -ne '(1366, 768)' -or
        $d.rendering_driver -ne 'opengl3_angle' -or $d.rendering_method -ne 'gl_compatibility' -or $d.gpu -notmatch 'Direct3D11|D3D11' -or
        $d.engine -ne '4.7.2-stable (official)' -or
        $d.fixture.sample_us -ne 5000000 -or $d.fixture.warmup_us -ne 1000000 -or
        $d.fixture.case_count -ne $plan.Count -or @($d.comparisons).Count -ne $plan.Count -or @($d.representation_preflight).Count -ne 8) {
        throw "Unexpected or incomplete representation report: $($Report.file). Error: $($d.error)"
    }
    for ($i=0; $i -lt $plan.Count; $i++) {
        $r = $d.comparisons[$i]; $mode = $plan[$i]; $frozen = $i -gt 0
        if ($r.representation -ne $mode -or $r.page -ne 'communications' -or $r.frozen -ne $frozen -or
            $r.repeat -ne $(if ($i -le 4) { 1 } else { 2 }) -or $r.rate -ne 1 -or $r.sample_us -ne 5000000 -or
            $r.wall_us -lt 5000000 -or $r.frames -le 0 -or $r.drawn_frames -le 0 -or $r.canvas_samples -le 0 -or
            $r.sample_end_unix_seconds -le $r.sample_start_unix_seconds -or $r.comms_context.page -ne 'communications' -or
            $r.source_parked -ne ($mode -in @('F','G','S'))) { throw "Representation workload mismatch at case $i" }
        foreach ($coverage in @($r.production_start,$r.production_end)) {
            if (-not $coverage.valid -or $coverage.shell.baked -ne 12 -or $coverage.shell.total -ne 12 -or
                $coverage.comms.baked -ne 20 -or $coverage.comms.total -ne 20 -or -not $coverage.compact.valid) {
                throw "Production controller coverage mismatch at representation case $i"
            }
        }
        if ($frozen) {
            $pre = $d.representation_preflight[$i-1]
            if ($r.advanced_seconds -ne 0 -or $r.publications -ne 0 -or $r.max_channel_delta_start -ne 0 -or
                $r.max_channel_delta_end -ne 0 -or $pre.mode -ne $mode -or $pre.max_channel_delta -ne 0) {
                throw "Frozen state or pixel equivalence rejected at case $i"
            }
            $draws = switch ($mode) { A { $d.reference_counts.draws } F { 1 } G { 1 } S { 320 } }
            $objects = switch ($mode) { A { $d.reference_counts.objects } F { 1 } default { 1920 } }
            $primitives = switch ($mode) { A { $d.reference_counts.primitives } F { 2 } default { 3840 } }
            if ($pre.counts.draws -ne $draws -or $pre.counts.objects -ne $objects -or $pre.counts.primitives -ne $primitives -or
                $r.canvas_draw_calls_mean -ne $draws -or $r.canvas_draw_calls_max -ne $draws -or
                $r.canvas_objects_mean -ne $objects -or $r.canvas_primitives_mean -ne $primitives) {
                throw "Representation draw/object/primitive counters rejected at case $i"
            }
        } elseif ($r.advanced_seconds -le 0 -or $r.publications -le 0) {
            throw 'Live production context did not advance and publish.'
        }
    }
    return $d.comparisons
}
# The omission is deliberately not pixel-equivalent. A, C and R must be;
# C has no child work during timing and R has one update per drawn frame.
function Assert-PrefixCounts($Counts,$Reference,$Omitted,$Child,[string]$Mode,[bool]$Updated) {
    if ([bool]$Counts.updated -ne $Updated) { throw 'Incorrect prefix update classification.' }
    foreach ($key in @('draws','objects','primitives')) {
        $root = $Counts.root.$key; $extra = $Counts.child.$key
        if ($Counts.whole.$key -ne ($root + $extra + $Reference.whole.$key - $Reference.root.$key)) { throw "Prefix whole-frame $key accounting mismatch." }
        if ($extra -ne $(if ($Updated) { $Child.$key } else { 0 })) { throw "Prefix child $key mismatch." }
        if ($Mode -eq 'A' -and $root -ne $Reference.root.$key) { throw "Native restoration $key mismatch." }
        if ($Mode -eq 'O' -and $root -ne $Omitted.$key) { throw "Omission $key mismatch." }
    }
    if ($Mode -in @('C','R') -and ($Counts.root.objects -ne ($Omitted.objects + 1) -or
        $Counts.root.primitives -ne ($Omitted.primitives + 2) -or $Counts.root.draws -gt ($Omitted.draws + 1))) {
        throw 'Prefix replay is not a single replacement quad.'
    }
}
function Assert-PrefixReport($Report,[string]$Revision) {
    $d = $Report.data
    $plan = @('A','O','C','R','R','C','O','A')
    if ($d.protocol -ne 'comms-opaque-prefix-v1' -or $d.revision -ne $Revision -or
        $d.interrupted -or $d.error -or $d.max_fps -ne 0 -or $d.vsync_actual -ne 0 -or $d.embedded -or
        $d.fps_overlay -or $d.palette -ne 'amber' -or $d.window_size -ne '(1366, 768)' -or
        $d.rendering_driver -ne 'opengl3_angle' -or $d.rendering_method -ne 'gl_compatibility' -or $d.gpu -notmatch 'Direct3D11|D3D11' -or
        $d.engine -ne '4.7.2-stable (official)' -or $d.fixture.sample_us -ne 5000000 -or $d.fixture.warmup_us -ne 1000000 -or
        $d.fixture.case_count -ne 8 -or @($d.comparisons).Count -ne 8 -or @($d.backing_preflight).Count -ne 8) {
        throw "Unexpected or incomplete prefix report: $($Report.file). Error: $($d.error)"
    }
    $ref = $d.backing_reference; $omit = $d.backing_omitted_root; $child = $d.backing_child_counts
    if (-not $d.backing_source.shared_world -or $d.backing_source.child_size -ne '(1366, 768)' -or
        @($d.backing_source.roots).Count -ne 3 -or $d.backing_source.items -le 3 -or
        $omit.draws -ge $ref.root.draws -or $omit.objects -ge $ref.root.objects -or $child.draws -le 0 -or $child.objects -le 0) {
        throw 'Prefix source or omission control invalid.'
    }
    for ($i=0; $i -lt 8; $i++) {
        $r = $d.comparisons[$i]; $pre = $d.backing_preflight[$i]; $mode = $plan[$i]; $refresh = $mode -eq 'R'
        if ($r.backing_mode -ne $mode -or $pre.mode -ne $mode -or $r.page -ne 'communications' -or -not $r.frozen -or
            $r.repeat -ne $(if ($i -lt 4) { 1 } else { 2 }) -or $r.rate -ne 1 -or $r.sample_us -ne 5000000 -or
            $r.wall_us -lt 5000000 -or $r.frames -le 0 -or $r.drawn_frames -le 0 -or $r.canvas_samples -le 0 -or
            $r.sample_end_unix_seconds -le $r.sample_start_unix_seconds -or $r.comms_context.page -ne 'communications' -or
            $r.advanced_seconds -ne 0 -or $r.publications -ne 0 -or $r.fallbacks -ne 0 -or
            $r.refresh_requests -ne $r.refresh_submissions -or $r.refresh_submissions -ne $(if ($refresh) { $r.drawn_frames } else { 0 }) -or
            (-not $refresh -and $r.generation_start -ne $r.generation_end)) { throw "Prefix workload/refresh invariant rejected at case $i" }
        foreach ($coverage in @($r.production_start,$r.production_end)) {
            if (-not $coverage.valid -or $coverage.shell.baked -ne 12 -or $coverage.shell.total -ne 12 -or
                $coverage.comms.baked -ne 20 -or $coverage.comms.total -ne 20 -or -not $coverage.compact.valid) {
                throw "Prefix production coverage rejected at case $i"
            }
        }
        foreach ($delta in @($pre.first_delta,$r.max_channel_delta_start,$r.max_channel_delta_end)) {
            if ($delta -lt 0 -or ($mode -eq 'A' -and $delta -ne 0) -or
                ($mode -eq 'O' -and ($delta -le 1 -or $delta -ge 256)) -or ($mode -in @('C','R') -and $delta -gt 1)) {
                throw "Prefix pixel gate rejected at case $i"
            }
        }
        $firstUpdated = $mode -in @('C','R')
        if ($pre.updates -ne $(if ($firstUpdated) { 1 } else { 0 })) { throw "Prefix first-frame capture count mismatch at case $i" }
        Assert-PrefixCounts $pre.first_counts $ref $omit $child $mode $firstUpdated
        Assert-PrefixCounts @{root=$r.root_mean;child=$r.child_mean;whole=$r.whole_mean;updated=$refresh} $ref $omit $child $mode $refresh
    }
    $single = $d.isolated_refresh; $selection = $d.selection_check; $restore = $d.backing_restore
    if ($single.submissions -ne 1 -or $single.max_delta -gt 1 -or $single.first_gap_us -le 0 -or $single.following_gap_us -le 0) { throw 'Isolated prefix refresh rejected.' }
    Assert-PrefixCounts $single.counts $ref $omit $child 'C' $true
    if ($selection.target -ne 'HF-01' -or $selection.first_delta -gt 1 -or $selection.settled_delta -gt 1 -or $selection.prefix_delta -ge 256 -or
        ($selection.prefix_changed -and $selection.first_submissions -ne 1)) { throw 'Prefix selection freshness rejected.' }
    if ($restore.max_delta -ne 0 -or $restore.fallbacks -ne 0 -or -not $restore.mask_restored -or -not $restore.child_released -or -not $restore.replay_released) { throw 'Prefix native teardown rejected.' }
    foreach ($key in @('draws','objects','primitives')) {
        if ($restore.root.$key -ne $ref.root.$key -or $restore.whole.$key -ne $ref.whole.$key) { throw 'Prefix teardown counter mismatch.' }
    }
    return $d.comparisons
}
# G4: same real commands and exact simulated seconds in matched treatments.
function Assert-ActivePrefixReport($Report,[string]$Revision) {
    $d = $Report.data
    if ($d.protocol -ne 'comms-active-prefix-v1' -or $d.revision -ne $Revision -or
        $d.interrupted -or $d.error -or $d.max_fps -ne 0 -or $d.vsync_actual -ne 0 -or $d.embedded -or
        $d.fps_overlay -or $d.palette -ne 'amber' -or $d.window_size -ne '(1366, 768)' -or
        $d.rendering_driver -ne 'opengl3_angle' -or $d.rendering_method -ne 'gl_compatibility' -or $d.gpu -notmatch 'Direct3D11|D3D11' -or
        $d.engine -ne '4.7.2-stable (official)' -or $d.fixture.sample_us -ne 5000000 -or
        $d.fixture.case_count -ne 12 -or @($d.comparisons).Count -ne 12 -or @($d.active_navigation).Count -ne 4 -or @($d.active_parity).Count -ne 1) {
        throw "Unexpected or incomplete active-prefix report: $($Report.file). Error: $($d.error)"
    }
    $modes = @('A','C','C','A')
    $matched = @{}
    for ($i=0; $i -lt 12; $i++) {
        $r = $d.comparisons[$i]; $group = [int][math]::Floor($i/3); $mode = $modes[$group]
        $repeat = if ($group -lt 2) {1} else {2}
        $workloads = if ($repeat -eq 1) { @('idle','traffic1','traffic5') } else { @('traffic5','traffic1','idle') }
        $workload = $workloads[$i%3]; $rate = if ($workload -eq 'traffic5') {5} else {1}
        if ($r.backing_mode -ne $mode -or $r.workload -ne $workload -or $r.repeat -ne $repeat -or
            $r.page -ne 'communications' -or $r.frozen -or $r.rate -ne $rate -or $r.sample_us -ne 5000000 -or
            $r.wall_us -lt 5000000 -or $r.wall_us -gt 7000000 -or $r.frames -le 0 -or $r.drawn_frames -le 0 -or
            $r.canvas_samples -le 0 -or $r.advanced_seconds -ne (5*$rate) -or $r.publications -ne ($r.advanced_seconds+$r.query_commands) -or
            $r.state_digest -notmatch '^[0-9a-f]{64}
    $inside = @($Samples | Where-Object { $_.start_unix -ge $Row.sample_start_unix_seconds -and $_.end_unix -le $Row.sample_end_unix_seconds })
    $cpuMs = 0.0; $wallMs = 0.0; $threads = @{}
    foreach ($sample in $inside) {
        $cpuMs += $sample.process_cpu_ms; $wallMs += $sample.duration_ms
        foreach ($thread in $sample.threads) {
            if (-not $threads.ContainsKey($thread.thread_key)) { $threads[$thread.thread_key] = @{cpu_ms=0.0; duration_ms=0.0; intervals=0} }
            $entry = $threads[$thread.thread_key]
            $entry.cpu_ms += $thread.cpu_ms; $entry.duration_ms += $sample.duration_ms; $entry.intervals++
        }
    }
    $threadSummary = @(foreach ($key in $threads.Keys) {
        $entry = $threads[$key]
        @{thread_key=$key; cpu_ms=$entry.cpu_ms; observed_duration_ms=$entry.duration_ms; intervals=$entry.intervals
            one_core_percent=100.0*$entry.cpu_ms/$entry.duration_ms}
    })
    $gpuInside = @($inside | Where-Object { $_.gpu.start_unix -ge $Row.sample_start_unix_seconds -and $_.gpu.end_unix -le $Row.sample_end_unix_seconds })
    $gpuRows = @($gpuInside | Where-Object { $_.gpu.available })
    $engines = @{}
    foreach ($sample in $gpuRows) {
        foreach ($instance in $sample.gpu.instances) {
            if (-not $engines.ContainsKey($instance.name)) { $engines[$instance.name] = [System.Collections.Generic.List[double]]::new() }
            $engines[$instance.name].Add($instance.utilization_percent)
        }
    }
    $engineSummary = @(foreach ($key in ($engines.Keys | Sort-Object)) {
        $stats = $engines[$key] | Measure-Object -Average -Maximum
        @{instance=$key; observations=$stats.Count; mean_percent=$stats.Average; max_percent=$stats.Maximum}
    })
    return @{
        cpu_intervals=$inside.Count; cpu_observed_ms=$wallMs
        process_one_core_percent= $(if ($wallMs -gt 0) { 100.0*$cpuMs/$wallMs } else { $null })
        process_machine_percent= $(if ($wallMs -gt 0) { 100.0*$cpuMs/$wallMs/$logical } else { $null })
        top_threads=@($threadSummary | Sort-Object { $_.cpu_ms } -Descending | Select-Object -First 8)
        gpu_query_intervals=$gpuInside.Count; gpu_available_intervals=$gpuRows.Count
        gpu_engines=$engineSummary; samples=$inside
    }
}
# The requested driver is not proof of the driver actually initialized.
# Preserve fallback captures as evidence, never score them as native GL.
function Get-BackendOutcome($Environment,[string]$Requested) {
    if (-not $Requested) { return 'default' }
    if ($Environment.rendering_method -ne 'gl_compatibility') { return 'unexpected_renderer' }
    if ($Environment.gpu -match 'llvmpipe|softpipe|SwiftShader|GDI Generic|Microsoft Basic Render Driver|WARP|software raster') { return 'software_adapter' }
    if ($Environment.rendering_driver -ne $Requested) { return 'fallback' }
    if ($Requested -eq 'opengl3' -and ($Environment.gpu -match 'ANGLE' -or $Environment.gpu_api -match 'ANGLE|OpenGL ES')) { return 'fallback' }
    if ($Requested -eq 'opengl3_angle' -and $Environment.gpu -notmatch 'ANGLE' -and $Environment.gpu_api -notmatch 'ANGLE') { return 'unexpected_adapter' }
    return 'matched'
}
function Get-ComparisonEnvironment($Environment,[bool]$AcrossBackends) {
    $copy = [ordered]@{}
    foreach ($key in $Environment.Keys) {
        if ($AcrossBackends -and $key -in @('rendering_driver','gpu','gpu_api')) { continue }
        $copy[$key] = $Environment[$key]
    }
    return ($copy | ConvertTo-Json -Depth 20 -Compress)
}
# Same-revision mode-only ABBA sequence, independent of sampler overhead.
function Get-RenderThreadPlan {
    return @('safe','separate','separate','safe')
}
# The pinned official 4.7.2 editor binary logs both the selected Separate
# OS flag and the renderer's actual threaded init branch. Safe has no
# dedicated startup message: require a complete verbose startup with
# the common API hash and neither Separate marker. This is source-backed
# startup evidence, not an OS thread/stack measurement.
function Get-RenderThreadEvidence([string]$Log,[string]$Engine,[string]$Requested) {
    $banner = $Log -match '(?m)Godot Engine v4\.7\.2\.stable\.official\.ed1daf0bf\b'
    $verbose = $Log -match '(?m)CORE API HASH:\s*\d+'
    $warning = $Log -match 'The separate rendering thread feature is experimental'
    $started = $Log -match 'RenderingServerWrapMT: Starting render thread'
    $errors = $Log -match '(?m)(^|\s)(SCRIPT ERROR|ERROR):'
    $effective = 'unverified'
    if ($Engine -eq '4.7.2-stable (official)' -and $banner -and $verbose -and -not $errors) {
        if ($warning -and $started) { $effective = 'separate' }
        elseif (-not $warning -and -not $started) { $effective = 'safe' }
    }
    $outcome = if ($effective -eq 'unverified') { 'unverified' } elseif ($effective -ne $Requested) { 'mismatch' } else { 'matched' }
    return @{requested=$Requested; effective=$effective; outcome=$outcome; pinned_banner=$banner; verbose_startup=$verbose
        separate_warning=$warning; threaded_init_marker=$started; engine_errors=$errors
        verification='pinned_verbose_startup_log'; lines=@($Log -split '\r?\n' | Where-Object {
            $_ -match 'Godot Engine v|CORE API HASH:|The separate rendering thread feature is experimental|RenderingServerWrapMT: Starting render thread|(^|\s)(SCRIPT ERROR|ERROR):'
        } | Select-Object -First 16)}
}
function Assert-RenderThreadCase($Case,[string]$Requested,[string]$Revision) {
    if ($Case.revision -ne $Revision -or $Case.mode -ne 'control' -or $null -ne $Case.telemetry -or
        $Case.render_thread.requested -ne $Requested -or $Case.render_thread.outcome -ne 'matched' -or
        $Case.render_thread.effective -ne $Requested -or $Case.render_thread.exit_code -ne 0) {
        throw "Unverified or failed render-thread case ($($Case.label)); inspect evidence and local logs."
    }
    if ((Get-BackendOutcome $Case.environment 'opengl3_angle') -ne 'matched') {
        throw "G8 requires the actual laptop Compatibility/ANGLE backend ($($Case.label))."
    }
}
# Preserve procedural controls independently of the game's production default.
# Historical revisions ignore the new override; --shell-baked remains valid.
function Get-ShellPolicyArgument([string]$Label,[bool]$UseBakedCandidate,[bool]$UseBakedBoth = $false) {
    if ($UseBakedBoth -or ($UseBakedCandidate -and $Label -eq 'candidate')) { return '--shell-baked' }
    return '--shell-procedural'
}
function Run-Case([string]$Label,[string]$Worktree,[string]$Revision,[bool]$Sample,[string]$Driver = '',[string]$ThreadMode = '') {
    $project = Join-Path $Worktree 'the-bunker-game'
    $folder = Join-Path $Worktree 'benchmarks\results'
    $mode = if ($Sample) { 'sampled' } else { 'control' }
    $backendName = if ($researchMode) { 'opengl3_angle' } elseif ($Driver) { $Driver } else { 'default' }
    Write-Host "Running $Label / $mode / $backendName. Do not change focus until the game closes."
    $launchArgs = if ($Driver) { "--rendering-method gl_compatibility --rendering-driver $Driver $scene" } else { $scene }
    $launchArgs += " -- $(Get-ShellPolicyArgument $Label ([bool]$BakedCandidate) ($SharedTier -in @('Data','Comms','Network','NetworkQuick','NetworkProfile','Software')))"
    if ($SharedTier) { $launchArgs += " --shared-tier=$($SharedTier.ToLowerInvariant())" }
    if ($ProductionComms) { $launchArgs += " --production-screening --comms-production --sat-production" }
    if ($researchMode) {
        $researchArg = if ($RasterActive) { '--active-backing-compare' } elseif ($RasterPrefix) { '--backing-compare' } else { '--representation-compare' }
        $launchArgs = "--verbose --rendering-method gl_compatibility --rendering-driver opengl3_angle --render-thread safe $launchArgs $researchArg"
    }
    if ($ThreadMode) {
        if ($Sample -or $Driver -or $ThreadMode -notin @('safe','separate')) { throw 'Invalid G8 case arguments.' }
        $launchArgs = "--verbose --render-thread $ThreadMode $launchArgs"
    }
    $logName = "$Label-$mode-$backendName"
    $process = $null
    $samples = [System.Collections.Generic.List[object]]::new()
    $sampleErrors = 0
    $report = $null
    try {
        $launched = UnixNow
        $process = New-GodotProcess $project $launchArgs $logName
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $previous = $null
        $next = 1.0
        while ($clock.Elapsed.TotalSeconds -lt $RunTimeoutSeconds) {
            if ($process.HasExited) { throw "Godot exited before report ($Label/$mode): $($process.ExitCode)." }
            $report = Find-Report $folder $process.Id $launched $expectedProtocol
            if ($null -ne $report) { break }
            if ($Sample -and $clock.Elapsed.TotalSeconds -ge $next) {
                try {
                    $current = Read-Cpu $process
                    if ($null -ne $previous) {
                        $interval = Read-Interval $previous $current $process
                        if ($null -ne $interval) { $samples.Add($interval) }
                    }
                    $previous = $current
                } catch { $sampleErrors++; $previous = $null }
                $next = $clock.Elapsed.TotalSeconds + $SampleSeconds
            }
            Start-Sleep -Milliseconds 250
        }
        if ($null -eq $report) { throw "No completed report within timeout ($Label/$mode). Inspect local logs." }
        # Keep interrupted/invalid raw reports locally for failure diagnosis.
        try {
            if ($RasterActive) {
                $sharedRows = @(Assert-ActivePrefixReport $report $Revision); $row = $sharedRows[0]
            } elseif ($RasterPrefix) {
                $sharedRows = @(Assert-PrefixReport $report $Revision); $row = $sharedRows[0]
            } elseif ($Representation) {
                $sharedRows = @(Assert-RepresentationReport $report $Revision); $row = $sharedRows[0]
            } elseif ($SharedTier) {
                $skin = if ($SharedTier -eq 'Data') { 'baked' } elseif ($BakedCandidate) { if ($Label -eq 'candidate') { 'baked' } else { 'procedural' } } else { '' }
                $sharedRows = @(Assert-SharedReport $report $Revision $SharedTier $skin ([bool]$ProductionComms)); $row = $sharedRows[0]
            }
            else { $row = Assert-Report $report $Revision }
        } catch {
            Copy-Item -LiteralPath $report.file,$report.txt -Destination $tempRoot
            if ($researchMode) {
                # Preserve rejected research evidence for analysis; never mark it accepted.
                foreach ($source in @($report.file,$report.txt)) {
                    $target = Join-Path $outputDir (Split-Path $source -Leaf)
                    if (-not (Test-Path -LiteralPath $target)) { Copy-Item -LiteralPath $source -Destination $target }
                }
            }
            throw
        }
        $summary = if ($Sample) { Summarize-Samples $samples $row } else { $null }
        foreach ($source in @($report.file,$report.txt)) {
            $target = Join-Path $outputDir (Split-Path $source -Leaf)
            if (Test-Path -LiteralPath $target) { throw "Refusing to overwrite $target" }
            Copy-Item -LiteralPath $source -Destination $target
        }
        $result = @{
            label=$Label; mode=$mode; revision=$Revision; report_json=(Split-Path $report.file -Leaf); report_txt=(Split-Path $report.txt -Leaf)
            process_id=$process.Id; mean_fps=$row.mean_fps; p50_us=$row.p50_us; p95_us=$row.p95_us; p99_us=$row.p99_us
            sample_start_unix=$row.sample_start_unix_seconds; sample_end_unix=$row.sample_end_unix_seconds
            environment=[ordered]@{engine=$report.data.engine; cpu=$report.data.cpu; gpu=$report.data.gpu; gpu_api=$report.data.gpu_api
                rendering_driver=$report.data.rendering_driver; rendering_method=$report.data.rendering_method; window_size=$report.data.window_size; resolution=$report.data.resolution
                palette=$report.data.palette; fps_overlay=$report.data.fps_overlay; resolution_audit=$report.data.resolution_audit
                max_fps=$report.data.max_fps; vsync_actual=$report.data.vsync_actual; fixture=$report.data.fixture}
            sample_errors=$sampleErrors; telemetry=$summary
        }
        if ($SharedTier) {
            # The first row is not a run-wide statistic.
            foreach ($key in @('mean_fps','p50_us','p95_us','p99_us','sample_start_unix','sample_end_unix')) { $result.Remove($key) }
            $result.comparisons = $sharedRows; $result.shared_tier = $SharedTier; $result.fixture_hashes = $sharedFixtureHashes
        }
        $result.requested_driver = $backendName
        $result.backend_outcome = Get-BackendOutcome $result.environment $(if ($researchMode) { 'opengl3_angle' } else { $Driver })
        if ($Driver -and $result.backend_outcome -ne 'matched') {
            # Include only relevant engine messages, not the full local log.
            $log = Join-Path $tempRoot "$logName.godot.log"
            $result.backend_messages = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue |
                Where-Object { $_ -match 'switching to ANGLE|switching to native OpenGL|low quality OpenGL|Could not initialize|software raster' } |
                Select-Object -First 8)
            Write-Warning "Requested $Driver; actual $($result.environment.rendering_driver), outcome $($result.backend_outcome)."
        }
        $results.Add($result)
        if ($ThreadMode -or $researchMode) {
            $checkedThreadMode = if ($researchMode) { 'safe' } else { $ThreadMode }
            # Save the raw report before shutdown validation. The scene
            # holds a completion screen open, so request normal close;
            # a forced kill is not an accepted successful G8 lifecycle.
            $result.render_thread = @{requested=$checkedThreadMode;effective='unverified';outcome='unverified';exit_code=$null}
            if (-not $process.HasExited) {
                $null = $process.CloseMainWindow()
                if (-not $process.WaitForExit(10000)) { throw "G8 graceful shutdown timed out ($Label)." }
            }
            $exitCode = $process.ExitCode
            $logPath = Join-Path $tempRoot "$logName.godot.log"
            $logText = if (Test-Path -LiteralPath $logPath -PathType Leaf) { [string](Get-Content -LiteralPath $logPath -Raw) } else { '' }
            $result.render_thread = Get-RenderThreadEvidence $logText $result.environment.engine $checkedThreadMode
            $result.render_thread.exit_code = $exitCode
            Assert-RenderThreadCase $result $checkedThreadMode $Revision
            if ($RasterActive) {
                $result.canvas_counters = [ordered]@{draw_calls=$row.root_draws_mean; child_draw_calls=$row.child_draws_mean; whole_draw_calls=$row.whole_draws_mean}
            } else {
                $result.canvas_counters = [ordered]@{draw_calls=$row.canvas_draw_calls_mean; objects=$row.canvas_objects_mean; primitives=$row.canvas_primitives_mean}
            }
            Write-Host "  Requested $checkedThreadMode; effective $($result.render_thread.effective), clean exit $exitCode."
        }
        if ($SharedTier) { Write-Host "  Completed $($sharedRows.Count) matched-plan cases." }
        else { Write-Host ('  {0:F2} FPS / p50 {1:F2} ms' -f $row.mean_fps,($row.p50_us/1000)) }
    } finally { Stop-OwnedProcess $process }
}
$success = $false
$handledUnavailable = $false
$backendStatus = if ($CompareBackends) { 'pending' } else { 'not_requested' }
$threadStatus = if ($CompareRenderThreads) { 'pending' } else { 'not_requested' }
$failure = $null
try {
    $baseTree = Join-Path $tempRoot 'baseline'
    $candidateTree = Join-Path $tempRoot 'candidate'
    $specs = if ($CompareRenderThreads -or $commsSingle) { @(@{path=$candidateTree; revision=$candidate}) } else { @(@{path=$baseTree; revision=$baseline},@{path=$candidateTree; revision=$candidate}) }
    foreach ($spec in $specs) {
        $null = Invoke-Git @('worktree','add','--detach',$spec.path,$spec.revision)
        $worktrees.Add($spec.path)
        if (-not (Test-Path -LiteralPath (Join-Path $spec.path ('the-bunker-game/' + $scene.Substring(6))))) {
            throw 'Both revisions must contain the matched capture scene.'
        }
    }
    if ($commsSingle) {
        $singleFixtureFiles = @('tests/shared_graphics_compare.tscn','tests/shared_graphics_compare.gd','simulation/debug/profile_report.gd')
        if ($RasterPrefix -or $RasterActive) { $singleFixtureFiles += 'tests/comms_backing_pilot.gd' }
        if ($RasterActive) { $singleFixtureFiles += 'tests/comms_backing_active.gd' }
        foreach ($relative in $singleFixtureFiles) {
            $sharedFixtureHashes[$relative] = (Get-FileHash -LiteralPath (Join-Path $candidateTree "the-bunker-game/$relative")).Hash
        }
    } elseif ($SharedTier) {
        # Only the two diagnostic files from the committed candidate may be
        # injected into the detached baseline. Never copy production code or
        # use the working checkout's uncommitted fixture.
        foreach ($relative in @('tests/shared_graphics_compare.tscn','tests/shared_graphics_compare.gd')) {
            $source = Join-Path $candidateTree "the-bunker-game/$relative"
            $target = Join-Path $baseTree "the-bunker-game/$relative"
            $sharedFixtureHashes[$relative] = (Get-FileHash -LiteralPath $source).Hash
            Copy-Item -LiteralPath $source -Destination $target -Force
            if ((Get-FileHash -LiteralPath $target).Hash -ne $sharedFixtureHashes[$relative]) { throw "Fixture injection mismatch: $relative" }
        }
        $relative = 'simulation/debug/profile_report.gd'
        $a = (Get-FileHash -LiteralPath (Join-Path $baseTree "the-bunker-game/$relative")).Hash
        $b = (Get-FileHash -LiteralPath (Join-Path $candidateTree "the-bunker-game/$relative")).Hash
        if ($a -ne $b) { throw "Report writer differs: $relative" }
        $sharedFixtureHashes[$relative] = $a
    } elseif (-not $CompareRenderThreads) {
    foreach ($relative in @('tests/comms_etw_capture.tscn','tests/shared_graphics_compare.gd','simulation/debug/profile_report.gd')) {
        $a = (Get-FileHash -LiteralPath (Join-Path $baseTree "the-bunker-game/$relative")).Hash
        $b = (Get-FileHash -LiteralPath (Join-Path $candidateTree "the-bunker-game/$relative")).Hash
        if ($a -ne $b) { throw "Diagnostic differs between revisions: $relative" }
    }
    }
    if ($commsSingle) {
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        Run-Case 'candidate' $candidateTree $candidate $false
        if ($results.Count -ne 1) { throw 'Incomplete single-revision screening.' }
    } elseif ($SharedTier) {
        Import-Project (Join-Path $baseTree 'the-bunker-game') 'baseline'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        if ($ReverseSharedOrder) {
            Run-Case 'candidate' $candidateTree $candidate $false
            Run-Case 'baseline' $baseTree $baseline $false
        } else {
            Run-Case 'baseline' $baseTree $baseline $false
            Run-Case 'candidate' $candidateTree $candidate $false
        }
        if ($results.Count -ne 2) { throw 'Incomplete shared-shell pair.' }
    } elseif ($CompareRenderThreads) {
        Write-Host 'Importing one detached committed project for all four G8 controls.'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        $plan = @(Get-RenderThreadPlan)
        for ($i=0; $i -lt $plan.Count; $i++) {
            $threadMode = $plan[$i]
            Run-Case ("g8-{0}-{1}" -f ($i+1),$threadMode) $candidateTree $candidate $false '' $threadMode
            # Compare immediately: don't spend more owner time on a mismatched fixture.
            if ((Get-ComparisonEnvironment $results[$i].environment $false) -ne (Get-ComparisonEnvironment $results[0].environment $false)) {
                throw 'G8 environment or fixture changed between controls.'
            }
        }
        if ($results.Count -ne $plan.Count) { throw 'Incomplete G8 sequence.' }
        $threadStatus = 'complete'
    } elseif ($CompareBackends) {
        Write-Host 'Importing candidate for native backend probe.'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        # Native first: the pinned engine may intentionally select ANGLE for
        # low-quality Intel OpenGL drivers. Do not bypass that policy.
        Run-Case 'candidate' $candidateTree $candidate $false 'opengl3'
        if ($results[0].backend_outcome -ne 'matched') {
            $backendStatus = 'unavailable_' + $results[0].backend_outcome
            $handledUnavailable = $true
            Write-Warning 'Native backend did not initialize as requested. Retaining the probe only; no native-vs-ANGLE performance comparison.'
        } else {
            Write-Host 'Native backend confirmed; importing baseline for full comparison.'
            Import-Project (Join-Path $baseTree 'the-bunker-game') 'baseline'
            Run-Case 'baseline' $baseTree $baseline $true 'opengl3'
            Run-Case 'baseline' $baseTree $baseline $false 'opengl3'
            Run-Case 'candidate' $candidateTree $candidate $true 'opengl3'
            Run-Case 'baseline' $baseTree $baseline $false 'opengl3_angle'
            Run-Case 'candidate' $candidateTree $candidate $true 'opengl3_angle'
            Run-Case 'candidate' $candidateTree $candidate $false 'opengl3_angle'
            Run-Case 'baseline' $baseTree $baseline $true 'opengl3_angle'
            $backendStatus = 'complete'
            foreach ($case in $results) {
                if ($case.backend_outcome -ne 'matched') { throw "Backend mismatch: $($case.label) / $($case.mode) / $($case.requested_driver)" }
            }
        }
    } else {
        # Original validated ABBA workflow remains unchanged.
        Write-Host 'Importing both detached projects (first import can take a while).'
        Import-Project (Join-Path $baseTree 'the-bunker-game') 'baseline'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        Run-Case 'baseline' $baseTree $baseline $false
        Run-Case 'candidate' $candidateTree $candidate $true
        Run-Case 'candidate' $candidateTree $candidate $false
        Run-Case 'baseline' $baseTree $baseline $true
    }
    if (-not $handledUnavailable) {
        $reference = Get-ComparisonEnvironment $results[0].environment ([bool]$CompareBackends)
        foreach ($case in $results) {
            if ((Get-ComparisonEnvironment $case.environment ([bool]$CompareBackends)) -ne $reference) {
                throw 'Benchmark environment/fixture differed between cases. Raw reports retained; comparison not certified.'
            }
        }
        # Only the three backend-dependent fields may differ across driver
        # groups; within each group require exactly matching adapter/API.
        if ($CompareBackends) {
            foreach ($driver in @('opengl3','opengl3_angle')) {
                $group = @($results | Where-Object { $_.requested_driver -eq $driver })
                if ($group.Count -ne 4) { throw "Incomplete driver group: $driver" }
                $groupRef = Get-ComparisonEnvironment $group[0].environment $false
                foreach ($case in $group) {
                    if ((Get-ComparisonEnvironment $case.environment $false) -ne $groupRef) { throw "Mismatched environment within $driver" }
                }
            }
        }
        $success = $true
    }
} catch {
    $failure = $_.Exception.Message
    if ($CompareBackends) { $backendStatus = 'failed' }
    if ($CompareRenderThreads) { $threadStatus = 'failed' }
    throw
} finally {
    # Export first: cancellation during cleanup must not lose the summary.
    $bundle = @{
        schema=1; protocol=$(if ($SharedTier) { 'windows-shared-shell-v1' } elseif ($CompareRenderThreads) { 'windows-comms-render-threads-v1' } elseif ($CompareBackends) { 'windows-comms-backends-v1' } else { 'windows-comms-sampler-v1' })
        shared_tier=$SharedTier; production_comms=[bool]$ProductionComms; representation=[bool]$Representation; raster_prefix=[bool]$RasterPrefix; raster_active=[bool]$RasterActive; shared_fixture_hashes=$sharedFixtureHashes; reverse_shared_order=[bool]$ReverseSharedOrder; baked_candidate=[bool]$BakedCandidate; baked_both=($SharedTier -in @('Data','Comms','Network','NetworkQuick','NetworkProfile','Software')); comms_single=$commsSingle
        complete=$success; backend_comparison_status=$backendStatus; render_thread_comparison_status=$threadStatus; baseline_revision=$baseline; candidate_revision=$candidate
        requested_sample_seconds=$SampleSeconds; logical_processors=$logical; gpu_counter_class=$gpuClass
        gpu_class_available=($gpuSource -eq 'cim'); gpu_counter_available=$gpuSupported; gpu_counter_source=$gpuSource
        gpu_probe_error=$gpuProbeError; failure=$failure; cases=$results.ToArray()
        notes=@('CPU percentages are process CPU time per wall interval: 100% = one logical core; machine percentage divides by logical processor count.',
          'Thread percentages use only observed intervals; missing/exited threads are not zero. GPU formatted engine counters are delayed estimates, not execution timestamps.',
          'GPU engine instances are separate; do not sum different engines or infer total GPU saturation from process utilization.',
          'Controls use the same launch/report polling but no in-run CPU/GPU sampling. Compare control vs sampled FPS before interpreting telemetry.',
          'One run per mode; repeat close/anomalous results. No exclusive CPU/GPU decomposition, no ETW or function attribution.',
          'COMMS without explicit BaselineRef is a single-revision screening; with a baseline it is paired. Production shell baking requested; actual coverage recorded, native fallback allowed.',
          'Shared tiers are unsampled paired controls except COMMS screening; raw rows and fixture hashes are authoritative. QUICK is screening, FULL is steady-state only. Repeat with ReverseSharedOrder for close results. Diagnostic files injected into the detached baseline only; production files unchanged.',
          'Backend mode probes native first and preserves automatic engine fallback; group order not counterbalanced across drivers. A fallback probe is not a complete comparison.',
          'G8 uses the same revision and four unsampled verbose controls in Safe/Separate/Separate/Safe order; effective mode is inferred from pinned startup log evidence and clean completion, not a direct thread measurement. No clock/thermal control.')
    }
    $bundlePath = Join-Path $outputDir "render_sampler_$runId.json"
    $bundle | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $bundlePath -Encoding UTF8
    $textPath = [IO.Path]::ChangeExtension($bundlePath,'.txt')
    $lines = @("Windows render comparison / complete=$success / shared tier=$SharedTier / backend status=$backendStatus / thread status=$threadStatus","Baseline $baseline","Candidate $candidate","GPU counter source: $gpuSource")
    if ($failure) { $lines += "Failure: $failure" }
    foreach ($case in $results) {
        if ($SharedTier) {
            foreach ($r in $case.comparisons) {
                if ($RasterActive) {
                    $lines += ('{0} {1} {2} pass={3}: {4:F2} FPS / p50 {5:F2} ms / p95 {6:F2} ms / p99 {7:F2} ms / draws root {8:F1}, child {9:F1}, whole {10:F1} / refreshes {11} / active frames {12}' -f $case.label,$r.workload,$r.backing_mode,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),$r.root_draws_mean,$r.child_draws_mean,$r.whole_draws_mean,$r.refresh_submissions,$r.active_frames)
                    continue
                }
                if ($RasterPrefix) {
                    $lines += ('{0} {1} pass={2}: {3:F2} FPS / p50 {4:F2} ms / p95 {5:F2} ms / p99 {6:F2} ms / max {7:F2} ms / draws root {8:F1}, child {9:F1}, whole {10:F1} / refreshes {11}' -f $case.label,$r.backing_mode,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),($r.max_gap_us/1000),$r.root_mean.draws,$r.child_mean.draws,$r.whole_mean.draws,$r.refresh_submissions)
                    continue
                }
                if ($Representation) {
                    $lines += ('{0} {1} pass={2}: {3:F2} FPS / p50 {4:F2} ms / p95 {5:F2} ms / p99 {6:F2} ms / max {7:F2} ms / draws {8:F1} / objects {9:F1}' -f $case.label,$r.representation,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),($r.max_gap_us/1000),$r.canvas_draw_calls_mean,$r.canvas_objects_mean)
                    continue
                }
                if ($SharedTier -in @('Network','NetworkQuick','NetworkProfile')) {
                    $lines += ('{0} {1} omit={2} {3}x frozen={4} repeat={5}: {6:F2} FPS / p50 {7:F2} ms / p95 {8:F2} ms / p99 {9:F2} ms / draws {10:F1} / traffic frames {11}' -f $case.label,$r.workload,$r.omit,$r.rate,$r.frozen,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),$r.canvas_draw_calls_mean,$r.traffic_frames)
                    continue
                }
                if ($SharedTier -eq 'Software') {
                    $lines += ('{0} SOFTWARE {1} {2}x repeat={3}: {4:F2} FPS / p50 {5:F2} ms / p95 {6:F2} ms / p99 {7:F2} ms / draws {8:F1} / active frames {9} / cycles {10}' -f $case.label,$r.workload,$r.rate,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),$r.canvas_draw_calls_mean,$r.active_frames,$r.cycles)
                    continue
                }
                $lines += ('{0} {1} {2}x frozen={3} repeat={4}: {5:F2} FPS / p50 {6:F2} ms / p99 {7:F2} ms / draws {8:F1}' -f $case.label,$r.page,$r.rate,$r.frozen,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p99_us/1000),$r.canvas_draw_calls_mean)
            }
            continue
        }
        $lines += ('{0} {1}: {2:F2} FPS, p50 {3:F2} ms, p95 {4:F2} ms' -f $case.label,$case.mode,$case.mean_fps,($case.p50_us/1000),($case.p95_us/1000))
        $lines += "  Requested=$($case.requested_driver), actual=$($case.environment.rendering_driver), outcome=$($case.backend_outcome)"
        if ($case.ContainsKey('render_thread')) {
            $rt = $case.render_thread
            $lines += "  Render thread requested=$($rt.requested), effective=$($rt.effective), outcome=$($rt.outcome), exit=$($rt.exit_code)"
        }
        if ($null -ne $case.telemetry) {
            $t = $case.telemetry
            $lines += "  CPU intervals=$($t.cpu_intervals), one-core %=$($t.process_one_core_percent), machine %=$($t.process_machine_percent); GPU available $($t.gpu_available_intervals)/$($t.gpu_query_intervals)"
            foreach ($engine in $t.gpu_engines) { $lines += ('  {0}: mean {1:F2}%, max {2:F2}%, n={3}' -f $engine.instance,$engine.mean_percent,$engine.max_percent,$engine.observations) }
        }
    }
    if ($SharedTier -and $success -and -not $commsSingle) {
        $a = @($results | Where-Object { $_.label -eq 'baseline' })[0]
        $b = @($results | Where-Object { $_.label -eq 'candidate' })[0]
        $lines += 'Matched case changes (candidate minus baseline, descriptive only):'
        for ($i=0; $i -lt $a.comparisons.Count; $i++) {
            $x = $a.comparisons[$i]; $y = $b.comparisons[$i]
            $lines += ('{0} {1}x frozen={2} repeat={3}: FPS {4:+0.00;-0.00;0.00}, p50 {5:+0.00;-0.00;0.00} ms, draws {6:+0.0;-0.0;0.0}' -f $x.page,$x.rate,$x.frozen,$x.repeat,($y.mean_fps-$x.mean_fps),(($y.p50_us-$x.p50_us)/1000),($y.canvas_draw_calls_mean-$x.canvas_draw_calls_mean))
        }
    }
    $lines | Set-Content -LiteralPath $textPath -Encoding UTF8
    Write-Host "Reports: $bundlePath"
    $cleanupOk = $true
    foreach ($tree in $worktrees) {
        if (-not (Remove-OwnedWorktree $tree)) { $cleanupOk = $false }
    }
    # Keep small diagnostic logs; avoid a second unbounded recursive deletion.
    # No automatic broad prune or deletion of worktrees from other invocations.
    if (-not $cleanupOk -or -not ($success -or $handledUnavailable)) {
        Write-Warning "Local diagnostic files retained: $tempRoot"
    }
    Write-Host "Benchmark finished; cleanup successful: $cleanupOk. Reports are ready."
}
 -or $r.fallbacks -ne 0 -or
            $r.refresh_submissions -lt 0 -or $r.refresh_submissions -gt $r.drawn_frames -or $r.dirty_gaps.count -ne $r.refresh_submissions -or
            ($r.hit_gaps.count + $r.dirty_gaps.count + $r.following_gaps.count) -ne $r.frames -or
            [math]::Abs($r.whole_draws_mean-$r.root_draws_mean-$r.child_draws_mean) -gt 0.00001 -or
            ($mode -eq 'A' -and ($r.refresh_submissions -ne 0 -or $r.child_draws_mean -ne 0))) {
            throw "Active prefix workload/counter mismatch at case $i"
        }
        foreach ($coverage in @($r.production_start,$r.production_end)) {
            if (-not $coverage.valid -or $coverage.shell.baked -ne 12 -or $coverage.shell.total -ne 12 -or
                $coverage.comms.baked -ne 20 -or $coverage.comms.total -ne 20 -or -not $coverage.compact.valid) {
                throw "Active prefix production coverage mismatch at case $i"
            }
        }
        if ($workload -eq 'idle') {
            if ($r.active_frames -ne 0 -or $r.query_commands -ne 0) { throw 'Idle workload generated traffic.' }
        } elseif ($r.active_frames -lt 5 -or $r.moving_frames -lt 2 -or $r.query_commands -lt 2 -or $r.active_gaps.count -ne $r.active_frames) {
            throw 'Real moving traffic not observed.'
        }
        $signature = "$($r.state_digest):$($r.publications):$($r.query_commands)"
        if ($matched.ContainsKey($workload) -and $matched[$workload] -ne $signature) { throw 'Matched simulation state/command sequence differs.' }
        $matched[$workload] = $signature
    }
    $parity = $d.active_parity[0]
    if ($parity.first_delta -gt 1 -or $parity.second_delta -gt 1 -or -not $parity.motion_matched -or
        $parity.foreground_only_updates -ne 0 -or @($parity.real_pulses).Count -lt 1) { throw 'Traffic pose parity rejected.' }
    for ($i=0; $i -lt 4; $i++) {
        $n = $d.active_navigation[$i]; $mode = if ($i -lt 2) {'A'} else {'C'}
        if ($n.mode -ne $mode -or $n.entry -ne ($i%2+1) -or $n.selected -ne 'HF-01' -or
            $n.native_first_us -le 0 -or $n.ready_us -lt $n.native_first_us -or $n.pointer_first_us -le 0 -or
            $n.leave_us -le 0 -or $n.first_delta -gt 1 -or $n.settled_delta -gt 1 -or
            ($mode -eq 'C' -and ($n.capture_us -le 0 -or $n.selection_updates -le 0))) { throw 'Navigation/pointer receipt rejected.' }
    }
    return $d.comparisons
}
function Summarize-Samples($Samples,$Row) {
    $inside = @($Samples | Where-Object { $_.start_unix -ge $Row.sample_start_unix_seconds -and $_.end_unix -le $Row.sample_end_unix_seconds })
    $cpuMs = 0.0; $wallMs = 0.0; $threads = @{}
    foreach ($sample in $inside) {
        $cpuMs += $sample.process_cpu_ms; $wallMs += $sample.duration_ms
        foreach ($thread in $sample.threads) {
            if (-not $threads.ContainsKey($thread.thread_key)) { $threads[$thread.thread_key] = @{cpu_ms=0.0; duration_ms=0.0; intervals=0} }
            $entry = $threads[$thread.thread_key]
            $entry.cpu_ms += $thread.cpu_ms; $entry.duration_ms += $sample.duration_ms; $entry.intervals++
        }
    }
    $threadSummary = @(foreach ($key in $threads.Keys) {
        $entry = $threads[$key]
        @{thread_key=$key; cpu_ms=$entry.cpu_ms; observed_duration_ms=$entry.duration_ms; intervals=$entry.intervals
            one_core_percent=100.0*$entry.cpu_ms/$entry.duration_ms}
    })
    $gpuInside = @($inside | Where-Object { $_.gpu.start_unix -ge $Row.sample_start_unix_seconds -and $_.gpu.end_unix -le $Row.sample_end_unix_seconds })
    $gpuRows = @($gpuInside | Where-Object { $_.gpu.available })
    $engines = @{}
    foreach ($sample in $gpuRows) {
        foreach ($instance in $sample.gpu.instances) {
            if (-not $engines.ContainsKey($instance.name)) { $engines[$instance.name] = [System.Collections.Generic.List[double]]::new() }
            $engines[$instance.name].Add($instance.utilization_percent)
        }
    }
    $engineSummary = @(foreach ($key in ($engines.Keys | Sort-Object)) {
        $stats = $engines[$key] | Measure-Object -Average -Maximum
        @{instance=$key; observations=$stats.Count; mean_percent=$stats.Average; max_percent=$stats.Maximum}
    })
    return @{
        cpu_intervals=$inside.Count; cpu_observed_ms=$wallMs
        process_one_core_percent= $(if ($wallMs -gt 0) { 100.0*$cpuMs/$wallMs } else { $null })
        process_machine_percent= $(if ($wallMs -gt 0) { 100.0*$cpuMs/$wallMs/$logical } else { $null })
        top_threads=@($threadSummary | Sort-Object { $_.cpu_ms } -Descending | Select-Object -First 8)
        gpu_query_intervals=$gpuInside.Count; gpu_available_intervals=$gpuRows.Count
        gpu_engines=$engineSummary; samples=$inside
    }
}
# The requested driver is not proof of the driver actually initialized.
# Preserve fallback captures as evidence, never score them as native GL.
function Get-BackendOutcome($Environment,[string]$Requested) {
    if (-not $Requested) { return 'default' }
    if ($Environment.rendering_method -ne 'gl_compatibility') { return 'unexpected_renderer' }
    if ($Environment.gpu -match 'llvmpipe|softpipe|SwiftShader|GDI Generic|Microsoft Basic Render Driver|WARP|software raster') { return 'software_adapter' }
    if ($Environment.rendering_driver -ne $Requested) { return 'fallback' }
    if ($Requested -eq 'opengl3' -and ($Environment.gpu -match 'ANGLE' -or $Environment.gpu_api -match 'ANGLE|OpenGL ES')) { return 'fallback' }
    if ($Requested -eq 'opengl3_angle' -and $Environment.gpu -notmatch 'ANGLE' -and $Environment.gpu_api -notmatch 'ANGLE') { return 'unexpected_adapter' }
    return 'matched'
}
function Get-ComparisonEnvironment($Environment,[bool]$AcrossBackends) {
    $copy = [ordered]@{}
    foreach ($key in $Environment.Keys) {
        if ($AcrossBackends -and $key -in @('rendering_driver','gpu','gpu_api')) { continue }
        $copy[$key] = $Environment[$key]
    }
    return ($copy | ConvertTo-Json -Depth 20 -Compress)
}
# Same-revision mode-only ABBA sequence, independent of sampler overhead.
function Get-RenderThreadPlan {
    return @('safe','separate','separate','safe')
}
# The pinned official 4.7.2 editor binary logs both the selected Separate
# OS flag and the renderer's actual threaded init branch. Safe has no
# dedicated startup message: require a complete verbose startup with
# the common API hash and neither Separate marker. This is source-backed
# startup evidence, not an OS thread/stack measurement.
function Get-RenderThreadEvidence([string]$Log,[string]$Engine,[string]$Requested) {
    $banner = $Log -match '(?m)Godot Engine v4\.7\.2\.stable\.official\.ed1daf0bf\b'
    $verbose = $Log -match '(?m)CORE API HASH:\s*\d+'
    $warning = $Log -match 'The separate rendering thread feature is experimental'
    $started = $Log -match 'RenderingServerWrapMT: Starting render thread'
    $errors = $Log -match '(?m)(^|\s)(SCRIPT ERROR|ERROR):'
    $effective = 'unverified'
    if ($Engine -eq '4.7.2-stable (official)' -and $banner -and $verbose -and -not $errors) {
        if ($warning -and $started) { $effective = 'separate' }
        elseif (-not $warning -and -not $started) { $effective = 'safe' }
    }
    $outcome = if ($effective -eq 'unverified') { 'unverified' } elseif ($effective -ne $Requested) { 'mismatch' } else { 'matched' }
    return @{requested=$Requested; effective=$effective; outcome=$outcome; pinned_banner=$banner; verbose_startup=$verbose
        separate_warning=$warning; threaded_init_marker=$started; engine_errors=$errors
        verification='pinned_verbose_startup_log'; lines=@($Log -split '\r?\n' | Where-Object {
            $_ -match 'Godot Engine v|CORE API HASH:|The separate rendering thread feature is experimental|RenderingServerWrapMT: Starting render thread|(^|\s)(SCRIPT ERROR|ERROR):'
        } | Select-Object -First 16)}
}
function Assert-RenderThreadCase($Case,[string]$Requested,[string]$Revision) {
    if ($Case.revision -ne $Revision -or $Case.mode -ne 'control' -or $null -ne $Case.telemetry -or
        $Case.render_thread.requested -ne $Requested -or $Case.render_thread.outcome -ne 'matched' -or
        $Case.render_thread.effective -ne $Requested -or $Case.render_thread.exit_code -ne 0) {
        throw "Unverified or failed render-thread case ($($Case.label)); inspect evidence and local logs."
    }
    if ((Get-BackendOutcome $Case.environment 'opengl3_angle') -ne 'matched') {
        throw "G8 requires the actual laptop Compatibility/ANGLE backend ($($Case.label))."
    }
}
# Preserve procedural controls independently of the game's production default.
# Historical revisions ignore the new override; --shell-baked remains valid.
function Get-ShellPolicyArgument([string]$Label,[bool]$UseBakedCandidate,[bool]$UseBakedBoth = $false) {
    if ($UseBakedBoth -or ($UseBakedCandidate -and $Label -eq 'candidate')) { return '--shell-baked' }
    return '--shell-procedural'
}
function Run-Case([string]$Label,[string]$Worktree,[string]$Revision,[bool]$Sample,[string]$Driver = '',[string]$ThreadMode = '') {
    $project = Join-Path $Worktree 'the-bunker-game'
    $folder = Join-Path $Worktree 'benchmarks\results'
    $mode = if ($Sample) { 'sampled' } else { 'control' }
    $backendName = if ($researchMode) { 'opengl3_angle' } elseif ($Driver) { $Driver } else { 'default' }
    Write-Host "Running $Label / $mode / $backendName. Do not change focus until the game closes."
    $launchArgs = if ($Driver) { "--rendering-method gl_compatibility --rendering-driver $Driver $scene" } else { $scene }
    $launchArgs += " -- $(Get-ShellPolicyArgument $Label ([bool]$BakedCandidate) ($SharedTier -in @('Data','Comms','Network','NetworkQuick','NetworkProfile','Software')))"
    if ($SharedTier) { $launchArgs += " --shared-tier=$($SharedTier.ToLowerInvariant())" }
    if ($ProductionComms) { $launchArgs += " --production-screening --comms-production --sat-production" }
    if ($researchMode) {
        $researchArg = if ($RasterActive) { '--active-backing-compare' } elseif ($RasterPrefix) { '--backing-compare' } else { '--representation-compare' }
        $launchArgs = "--verbose --rendering-method gl_compatibility --rendering-driver opengl3_angle --render-thread safe $launchArgs $researchArg"
    }
    if ($ThreadMode) {
        if ($Sample -or $Driver -or $ThreadMode -notin @('safe','separate')) { throw 'Invalid G8 case arguments.' }
        $launchArgs = "--verbose --render-thread $ThreadMode $launchArgs"
    }
    $logName = "$Label-$mode-$backendName"
    $process = $null
    $samples = [System.Collections.Generic.List[object]]::new()
    $sampleErrors = 0
    $report = $null
    try {
        $launched = UnixNow
        $process = New-GodotProcess $project $launchArgs $logName
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $previous = $null
        $next = 1.0
        while ($clock.Elapsed.TotalSeconds -lt $RunTimeoutSeconds) {
            if ($process.HasExited) { throw "Godot exited before report ($Label/$mode): $($process.ExitCode)." }
            $report = Find-Report $folder $process.Id $launched $expectedProtocol
            if ($null -ne $report) { break }
            if ($Sample -and $clock.Elapsed.TotalSeconds -ge $next) {
                try {
                    $current = Read-Cpu $process
                    if ($null -ne $previous) {
                        $interval = Read-Interval $previous $current $process
                        if ($null -ne $interval) { $samples.Add($interval) }
                    }
                    $previous = $current
                } catch { $sampleErrors++; $previous = $null }
                $next = $clock.Elapsed.TotalSeconds + $SampleSeconds
            }
            Start-Sleep -Milliseconds 250
        }
        if ($null -eq $report) { throw "No completed report within timeout ($Label/$mode). Inspect local logs." }
        # Keep interrupted/invalid raw reports locally for failure diagnosis.
        try {
            if ($RasterActive) {
                $sharedRows = @(Assert-ActivePrefixReport $report $Revision); $row = $sharedRows[0]
            } elseif ($RasterPrefix) {
                $sharedRows = @(Assert-PrefixReport $report $Revision); $row = $sharedRows[0]
            } elseif ($Representation) {
                $sharedRows = @(Assert-RepresentationReport $report $Revision); $row = $sharedRows[0]
            } elseif ($SharedTier) {
                $skin = if ($SharedTier -eq 'Data') { 'baked' } elseif ($BakedCandidate) { if ($Label -eq 'candidate') { 'baked' } else { 'procedural' } } else { '' }
                $sharedRows = @(Assert-SharedReport $report $Revision $SharedTier $skin ([bool]$ProductionComms)); $row = $sharedRows[0]
            }
            else { $row = Assert-Report $report $Revision }
        } catch {
            Copy-Item -LiteralPath $report.file,$report.txt -Destination $tempRoot
            if ($researchMode) {
                # Preserve rejected research evidence for analysis; never mark it accepted.
                foreach ($source in @($report.file,$report.txt)) {
                    $target = Join-Path $outputDir (Split-Path $source -Leaf)
                    if (-not (Test-Path -LiteralPath $target)) { Copy-Item -LiteralPath $source -Destination $target }
                }
            }
            throw
        }
        $summary = if ($Sample) { Summarize-Samples $samples $row } else { $null }
        foreach ($source in @($report.file,$report.txt)) {
            $target = Join-Path $outputDir (Split-Path $source -Leaf)
            if (Test-Path -LiteralPath $target) { throw "Refusing to overwrite $target" }
            Copy-Item -LiteralPath $source -Destination $target
        }
        $result = @{
            label=$Label; mode=$mode; revision=$Revision; report_json=(Split-Path $report.file -Leaf); report_txt=(Split-Path $report.txt -Leaf)
            process_id=$process.Id; mean_fps=$row.mean_fps; p50_us=$row.p50_us; p95_us=$row.p95_us; p99_us=$row.p99_us
            sample_start_unix=$row.sample_start_unix_seconds; sample_end_unix=$row.sample_end_unix_seconds
            environment=[ordered]@{engine=$report.data.engine; cpu=$report.data.cpu; gpu=$report.data.gpu; gpu_api=$report.data.gpu_api
                rendering_driver=$report.data.rendering_driver; rendering_method=$report.data.rendering_method; window_size=$report.data.window_size; resolution=$report.data.resolution
                palette=$report.data.palette; fps_overlay=$report.data.fps_overlay; resolution_audit=$report.data.resolution_audit
                max_fps=$report.data.max_fps; vsync_actual=$report.data.vsync_actual; fixture=$report.data.fixture}
            sample_errors=$sampleErrors; telemetry=$summary
        }
        if ($SharedTier) {
            # The first row is not a run-wide statistic.
            foreach ($key in @('mean_fps','p50_us','p95_us','p99_us','sample_start_unix','sample_end_unix')) { $result.Remove($key) }
            $result.comparisons = $sharedRows; $result.shared_tier = $SharedTier; $result.fixture_hashes = $sharedFixtureHashes
        }
        $result.requested_driver = $backendName
        $result.backend_outcome = Get-BackendOutcome $result.environment $(if ($researchMode) { 'opengl3_angle' } else { $Driver })
        if ($Driver -and $result.backend_outcome -ne 'matched') {
            # Include only relevant engine messages, not the full local log.
            $log = Join-Path $tempRoot "$logName.godot.log"
            $result.backend_messages = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue |
                Where-Object { $_ -match 'switching to ANGLE|switching to native OpenGL|low quality OpenGL|Could not initialize|software raster' } |
                Select-Object -First 8)
            Write-Warning "Requested $Driver; actual $($result.environment.rendering_driver), outcome $($result.backend_outcome)."
        }
        $results.Add($result)
        if ($ThreadMode -or $researchMode) {
            $checkedThreadMode = if ($researchMode) { 'safe' } else { $ThreadMode }
            # Save the raw report before shutdown validation. The scene
            # holds a completion screen open, so request normal close;
            # a forced kill is not an accepted successful G8 lifecycle.
            $result.render_thread = @{requested=$checkedThreadMode;effective='unverified';outcome='unverified';exit_code=$null}
            if (-not $process.HasExited) {
                $null = $process.CloseMainWindow()
                if (-not $process.WaitForExit(10000)) { throw "G8 graceful shutdown timed out ($Label)." }
            }
            $exitCode = $process.ExitCode
            $logPath = Join-Path $tempRoot "$logName.godot.log"
            $logText = if (Test-Path -LiteralPath $logPath -PathType Leaf) { [string](Get-Content -LiteralPath $logPath -Raw) } else { '' }
            $result.render_thread = Get-RenderThreadEvidence $logText $result.environment.engine $checkedThreadMode
            $result.render_thread.exit_code = $exitCode
            Assert-RenderThreadCase $result $checkedThreadMode $Revision
            if ($RasterActive) {
                $result.canvas_counters = [ordered]@{draw_calls=$row.root_draws_mean; child_draw_calls=$row.child_draws_mean; whole_draw_calls=$row.whole_draws_mean}
            } else {
                $result.canvas_counters = [ordered]@{draw_calls=$row.canvas_draw_calls_mean; objects=$row.canvas_objects_mean; primitives=$row.canvas_primitives_mean}
            }
            Write-Host "  Requested $checkedThreadMode; effective $($result.render_thread.effective), clean exit $exitCode."
        }
        if ($SharedTier) { Write-Host "  Completed $($sharedRows.Count) matched-plan cases." }
        else { Write-Host ('  {0:F2} FPS / p50 {1:F2} ms' -f $row.mean_fps,($row.p50_us/1000)) }
    } finally { Stop-OwnedProcess $process }
}
$success = $false
$handledUnavailable = $false
$backendStatus = if ($CompareBackends) { 'pending' } else { 'not_requested' }
$threadStatus = if ($CompareRenderThreads) { 'pending' } else { 'not_requested' }
$failure = $null
try {
    $baseTree = Join-Path $tempRoot 'baseline'
    $candidateTree = Join-Path $tempRoot 'candidate'
    $specs = if ($CompareRenderThreads -or $commsSingle) { @(@{path=$candidateTree; revision=$candidate}) } else { @(@{path=$baseTree; revision=$baseline},@{path=$candidateTree; revision=$candidate}) }
    foreach ($spec in $specs) {
        $null = Invoke-Git @('worktree','add','--detach',$spec.path,$spec.revision)
        $worktrees.Add($spec.path)
        if (-not (Test-Path -LiteralPath (Join-Path $spec.path ('the-bunker-game/' + $scene.Substring(6))))) {
            throw 'Both revisions must contain the matched capture scene.'
        }
    }
    if ($commsSingle) {
        $singleFixtureFiles = @('tests/shared_graphics_compare.tscn','tests/shared_graphics_compare.gd','simulation/debug/profile_report.gd')
        if ($RasterPrefix -or $RasterActive) { $singleFixtureFiles += 'tests/comms_backing_pilot.gd' }
        if ($RasterActive) { $singleFixtureFiles += 'tests/comms_backing_active.gd' }
        foreach ($relative in $singleFixtureFiles) {
            $sharedFixtureHashes[$relative] = (Get-FileHash -LiteralPath (Join-Path $candidateTree "the-bunker-game/$relative")).Hash
        }
    } elseif ($SharedTier) {
        # Only the two diagnostic files from the committed candidate may be
        # injected into the detached baseline. Never copy production code or
        # use the working checkout's uncommitted fixture.
        foreach ($relative in @('tests/shared_graphics_compare.tscn','tests/shared_graphics_compare.gd')) {
            $source = Join-Path $candidateTree "the-bunker-game/$relative"
            $target = Join-Path $baseTree "the-bunker-game/$relative"
            $sharedFixtureHashes[$relative] = (Get-FileHash -LiteralPath $source).Hash
            Copy-Item -LiteralPath $source -Destination $target -Force
            if ((Get-FileHash -LiteralPath $target).Hash -ne $sharedFixtureHashes[$relative]) { throw "Fixture injection mismatch: $relative" }
        }
        $relative = 'simulation/debug/profile_report.gd'
        $a = (Get-FileHash -LiteralPath (Join-Path $baseTree "the-bunker-game/$relative")).Hash
        $b = (Get-FileHash -LiteralPath (Join-Path $candidateTree "the-bunker-game/$relative")).Hash
        if ($a -ne $b) { throw "Report writer differs: $relative" }
        $sharedFixtureHashes[$relative] = $a
    } elseif (-not $CompareRenderThreads) {
    foreach ($relative in @('tests/comms_etw_capture.tscn','tests/shared_graphics_compare.gd','simulation/debug/profile_report.gd')) {
        $a = (Get-FileHash -LiteralPath (Join-Path $baseTree "the-bunker-game/$relative")).Hash
        $b = (Get-FileHash -LiteralPath (Join-Path $candidateTree "the-bunker-game/$relative")).Hash
        if ($a -ne $b) { throw "Diagnostic differs between revisions: $relative" }
    }
    }
    if ($commsSingle) {
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        Run-Case 'candidate' $candidateTree $candidate $false
        if ($results.Count -ne 1) { throw 'Incomplete single-revision screening.' }
    } elseif ($SharedTier) {
        Import-Project (Join-Path $baseTree 'the-bunker-game') 'baseline'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        if ($ReverseSharedOrder) {
            Run-Case 'candidate' $candidateTree $candidate $false
            Run-Case 'baseline' $baseTree $baseline $false
        } else {
            Run-Case 'baseline' $baseTree $baseline $false
            Run-Case 'candidate' $candidateTree $candidate $false
        }
        if ($results.Count -ne 2) { throw 'Incomplete shared-shell pair.' }
    } elseif ($CompareRenderThreads) {
        Write-Host 'Importing one detached committed project for all four G8 controls.'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        $plan = @(Get-RenderThreadPlan)
        for ($i=0; $i -lt $plan.Count; $i++) {
            $threadMode = $plan[$i]
            Run-Case ("g8-{0}-{1}" -f ($i+1),$threadMode) $candidateTree $candidate $false '' $threadMode
            # Compare immediately: don't spend more owner time on a mismatched fixture.
            if ((Get-ComparisonEnvironment $results[$i].environment $false) -ne (Get-ComparisonEnvironment $results[0].environment $false)) {
                throw 'G8 environment or fixture changed between controls.'
            }
        }
        if ($results.Count -ne $plan.Count) { throw 'Incomplete G8 sequence.' }
        $threadStatus = 'complete'
    } elseif ($CompareBackends) {
        Write-Host 'Importing candidate for native backend probe.'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        # Native first: the pinned engine may intentionally select ANGLE for
        # low-quality Intel OpenGL drivers. Do not bypass that policy.
        Run-Case 'candidate' $candidateTree $candidate $false 'opengl3'
        if ($results[0].backend_outcome -ne 'matched') {
            $backendStatus = 'unavailable_' + $results[0].backend_outcome
            $handledUnavailable = $true
            Write-Warning 'Native backend did not initialize as requested. Retaining the probe only; no native-vs-ANGLE performance comparison.'
        } else {
            Write-Host 'Native backend confirmed; importing baseline for full comparison.'
            Import-Project (Join-Path $baseTree 'the-bunker-game') 'baseline'
            Run-Case 'baseline' $baseTree $baseline $true 'opengl3'
            Run-Case 'baseline' $baseTree $baseline $false 'opengl3'
            Run-Case 'candidate' $candidateTree $candidate $true 'opengl3'
            Run-Case 'baseline' $baseTree $baseline $false 'opengl3_angle'
            Run-Case 'candidate' $candidateTree $candidate $true 'opengl3_angle'
            Run-Case 'candidate' $candidateTree $candidate $false 'opengl3_angle'
            Run-Case 'baseline' $baseTree $baseline $true 'opengl3_angle'
            $backendStatus = 'complete'
            foreach ($case in $results) {
                if ($case.backend_outcome -ne 'matched') { throw "Backend mismatch: $($case.label) / $($case.mode) / $($case.requested_driver)" }
            }
        }
    } else {
        # Original validated ABBA workflow remains unchanged.
        Write-Host 'Importing both detached projects (first import can take a while).'
        Import-Project (Join-Path $baseTree 'the-bunker-game') 'baseline'
        Import-Project (Join-Path $candidateTree 'the-bunker-game') 'candidate'
        Run-Case 'baseline' $baseTree $baseline $false
        Run-Case 'candidate' $candidateTree $candidate $true
        Run-Case 'candidate' $candidateTree $candidate $false
        Run-Case 'baseline' $baseTree $baseline $true
    }
    if (-not $handledUnavailable) {
        $reference = Get-ComparisonEnvironment $results[0].environment ([bool]$CompareBackends)
        foreach ($case in $results) {
            if ((Get-ComparisonEnvironment $case.environment ([bool]$CompareBackends)) -ne $reference) {
                throw 'Benchmark environment/fixture differed between cases. Raw reports retained; comparison not certified.'
            }
        }
        # Only the three backend-dependent fields may differ across driver
        # groups; within each group require exactly matching adapter/API.
        if ($CompareBackends) {
            foreach ($driver in @('opengl3','opengl3_angle')) {
                $group = @($results | Where-Object { $_.requested_driver -eq $driver })
                if ($group.Count -ne 4) { throw "Incomplete driver group: $driver" }
                $groupRef = Get-ComparisonEnvironment $group[0].environment $false
                foreach ($case in $group) {
                    if ((Get-ComparisonEnvironment $case.environment $false) -ne $groupRef) { throw "Mismatched environment within $driver" }
                }
            }
        }
        $success = $true
    }
} catch {
    $failure = $_.Exception.Message
    if ($CompareBackends) { $backendStatus = 'failed' }
    if ($CompareRenderThreads) { $threadStatus = 'failed' }
    throw
} finally {
    # Export first: cancellation during cleanup must not lose the summary.
    $bundle = @{
        schema=1; protocol=$(if ($SharedTier) { 'windows-shared-shell-v1' } elseif ($CompareRenderThreads) { 'windows-comms-render-threads-v1' } elseif ($CompareBackends) { 'windows-comms-backends-v1' } else { 'windows-comms-sampler-v1' })
        shared_tier=$SharedTier; production_comms=[bool]$ProductionComms; representation=[bool]$Representation; raster_prefix=[bool]$RasterPrefix; raster_active=[bool]$RasterActive; shared_fixture_hashes=$sharedFixtureHashes; reverse_shared_order=[bool]$ReverseSharedOrder; baked_candidate=[bool]$BakedCandidate; baked_both=($SharedTier -in @('Data','Comms','Network','NetworkQuick','NetworkProfile','Software')); comms_single=$commsSingle
        complete=$success; backend_comparison_status=$backendStatus; render_thread_comparison_status=$threadStatus; baseline_revision=$baseline; candidate_revision=$candidate
        requested_sample_seconds=$SampleSeconds; logical_processors=$logical; gpu_counter_class=$gpuClass
        gpu_class_available=($gpuSource -eq 'cim'); gpu_counter_available=$gpuSupported; gpu_counter_source=$gpuSource
        gpu_probe_error=$gpuProbeError; failure=$failure; cases=$results.ToArray()
        notes=@('CPU percentages are process CPU time per wall interval: 100% = one logical core; machine percentage divides by logical processor count.',
          'Thread percentages use only observed intervals; missing/exited threads are not zero. GPU formatted engine counters are delayed estimates, not execution timestamps.',
          'GPU engine instances are separate; do not sum different engines or infer total GPU saturation from process utilization.',
          'Controls use the same launch/report polling but no in-run CPU/GPU sampling. Compare control vs sampled FPS before interpreting telemetry.',
          'One run per mode; repeat close/anomalous results. No exclusive CPU/GPU decomposition, no ETW or function attribution.',
          'COMMS without explicit BaselineRef is a single-revision screening; with a baseline it is paired. Production shell baking requested; actual coverage recorded, native fallback allowed.',
          'Shared tiers are unsampled paired controls except COMMS screening; raw rows and fixture hashes are authoritative. QUICK is screening, FULL is steady-state only. Repeat with ReverseSharedOrder for close results. Diagnostic files injected into the detached baseline only; production files unchanged.',
          'Backend mode probes native first and preserves automatic engine fallback; group order not counterbalanced across drivers. A fallback probe is not a complete comparison.',
          'G8 uses the same revision and four unsampled verbose controls in Safe/Separate/Separate/Safe order; effective mode is inferred from pinned startup log evidence and clean completion, not a direct thread measurement. No clock/thermal control.')
    }
    $bundlePath = Join-Path $outputDir "render_sampler_$runId.json"
    $bundle | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $bundlePath -Encoding UTF8
    $textPath = [IO.Path]::ChangeExtension($bundlePath,'.txt')
    $lines = @("Windows render comparison / complete=$success / shared tier=$SharedTier / backend status=$backendStatus / thread status=$threadStatus","Baseline $baseline","Candidate $candidate","GPU counter source: $gpuSource")
    if ($failure) { $lines += "Failure: $failure" }
    foreach ($case in $results) {
        if ($SharedTier) {
            foreach ($r in $case.comparisons) {
                if ($RasterActive) {
                    $lines += ('{0} {1} {2} pass={3}: {4:F2} FPS / p50 {5:F2} ms / p95 {6:F2} ms / p99 {7:F2} ms / draws root {8:F1}, child {9:F1}, whole {10:F1} / refreshes {11} / active frames {12}' -f $case.label,$r.workload,$r.backing_mode,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),$r.root_draws_mean,$r.child_draws_mean,$r.whole_draws_mean,$r.refresh_submissions,$r.active_frames)
                    continue
                }
                if ($RasterPrefix) {
                    $lines += ('{0} {1} pass={2}: {3:F2} FPS / p50 {4:F2} ms / p95 {5:F2} ms / p99 {6:F2} ms / max {7:F2} ms / draws root {8:F1}, child {9:F1}, whole {10:F1} / refreshes {11}' -f $case.label,$r.backing_mode,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),($r.max_gap_us/1000),$r.root_mean.draws,$r.child_mean.draws,$r.whole_mean.draws,$r.refresh_submissions)
                    continue
                }
                if ($Representation) {
                    $lines += ('{0} {1} pass={2}: {3:F2} FPS / p50 {4:F2} ms / p95 {5:F2} ms / p99 {6:F2} ms / max {7:F2} ms / draws {8:F1} / objects {9:F1}' -f $case.label,$r.representation,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),($r.max_gap_us/1000),$r.canvas_draw_calls_mean,$r.canvas_objects_mean)
                    continue
                }
                if ($SharedTier -in @('Network','NetworkQuick','NetworkProfile')) {
                    $lines += ('{0} {1} omit={2} {3}x frozen={4} repeat={5}: {6:F2} FPS / p50 {7:F2} ms / p95 {8:F2} ms / p99 {9:F2} ms / draws {10:F1} / traffic frames {11}' -f $case.label,$r.workload,$r.omit,$r.rate,$r.frozen,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),$r.canvas_draw_calls_mean,$r.traffic_frames)
                    continue
                }
                if ($SharedTier -eq 'Software') {
                    $lines += ('{0} SOFTWARE {1} {2}x repeat={3}: {4:F2} FPS / p50 {5:F2} ms / p95 {6:F2} ms / p99 {7:F2} ms / draws {8:F1} / active frames {9} / cycles {10}' -f $case.label,$r.workload,$r.rate,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p95_us/1000),($r.p99_us/1000),$r.canvas_draw_calls_mean,$r.active_frames,$r.cycles)
                    continue
                }
                $lines += ('{0} {1} {2}x frozen={3} repeat={4}: {5:F2} FPS / p50 {6:F2} ms / p99 {7:F2} ms / draws {8:F1}' -f $case.label,$r.page,$r.rate,$r.frozen,$r.repeat,$r.mean_fps,($r.p50_us/1000),($r.p99_us/1000),$r.canvas_draw_calls_mean)
            }
            continue
        }
        $lines += ('{0} {1}: {2:F2} FPS, p50 {3:F2} ms, p95 {4:F2} ms' -f $case.label,$case.mode,$case.mean_fps,($case.p50_us/1000),($case.p95_us/1000))
        $lines += "  Requested=$($case.requested_driver), actual=$($case.environment.rendering_driver), outcome=$($case.backend_outcome)"
        if ($case.ContainsKey('render_thread')) {
            $rt = $case.render_thread
            $lines += "  Render thread requested=$($rt.requested), effective=$($rt.effective), outcome=$($rt.outcome), exit=$($rt.exit_code)"
        }
        if ($null -ne $case.telemetry) {
            $t = $case.telemetry
            $lines += "  CPU intervals=$($t.cpu_intervals), one-core %=$($t.process_one_core_percent), machine %=$($t.process_machine_percent); GPU available $($t.gpu_available_intervals)/$($t.gpu_query_intervals)"
            foreach ($engine in $t.gpu_engines) { $lines += ('  {0}: mean {1:F2}%, max {2:F2}%, n={3}' -f $engine.instance,$engine.mean_percent,$engine.max_percent,$engine.observations) }
        }
    }
    if ($SharedTier -and $success -and -not $commsSingle) {
        $a = @($results | Where-Object { $_.label -eq 'baseline' })[0]
        $b = @($results | Where-Object { $_.label -eq 'candidate' })[0]
        $lines += 'Matched case changes (candidate minus baseline, descriptive only):'
        for ($i=0; $i -lt $a.comparisons.Count; $i++) {
            $x = $a.comparisons[$i]; $y = $b.comparisons[$i]
            $lines += ('{0} {1}x frozen={2} repeat={3}: FPS {4:+0.00;-0.00;0.00}, p50 {5:+0.00;-0.00;0.00} ms, draws {6:+0.0;-0.0;0.0}' -f $x.page,$x.rate,$x.frozen,$x.repeat,($y.mean_fps-$x.mean_fps),(($y.p50_us-$x.p50_us)/1000),($y.canvas_draw_calls_mean-$x.canvas_draw_calls_mean))
        }
    }
    $lines | Set-Content -LiteralPath $textPath -Encoding UTF8
    Write-Host "Reports: $bundlePath"
    $cleanupOk = $true
    foreach ($tree in $worktrees) {
        if (-not (Remove-OwnedWorktree $tree)) { $cleanupOk = $false }
    }
    # Keep small diagnostic logs; avoid a second unbounded recursive deletion.
    # No automatic broad prune or deletion of worktrees from other invocations.
    if (-not $cleanupOk -or -not ($success -or $handledUnavailable)) {
        Write-Warning "Local diagnostic files retained: $tempRoot"
    }
    Write-Host "Benchmark finished; cleanup successful: $cleanupOk. Reports are ready."
}
