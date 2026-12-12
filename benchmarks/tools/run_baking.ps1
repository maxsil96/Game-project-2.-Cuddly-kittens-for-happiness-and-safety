# Interactive Windows offline-baking runner; uses the current checkout.
# No preference edits, source rewriting, evidence-based skips or parallel captures.
[CmdletBinding()]
param(
    [string[]]$Bank = @('Sat'),
    [switch]$Verify,
    [switch]$Generate,
    [switch]$Preflight,
    [ValidateSet('Full','Quick','Regression')][string]$Tier = 'Full',
    [ValidateSet('amber','phosphor','spacecraft_blue','avionics_white')][string]$Palette,
    [ValidateSet('Laptop','Desktop')][string]$Target = 'Laptop',
    [switch]$IncludeAcceptance,
    [switch]$SavedPacing,
    [switch]$Import,
    [string]$GodotExe,
    [ValidateRange(60,3600)][int]$TimeoutSeconds = 1200
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Use an interactive Windows desktop. The underlying F6 scenes and headless preflight are cross-platform.' }
if (([int][bool]$Verify + [int][bool]$Generate + [int][bool]$Preflight) -ne 1) { throw 'Choose exactly one of -Verify, -Generate, or -Preflight.' }
if ($Generate -and $Tier -ne 'Full') { throw 'Generation must use the complete palette/state matrix.' }
if (($Tier -eq 'Regression') -ne [bool]$Palette) { throw '-Palette is required only with -Tier Regression.' }
$selected = @($Bank | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() })
$banks = [System.Collections.Generic.List[string]]::new()
foreach ($item in $selected) {
    $items = switch ($item) {
        Sat { @('sat_compact','sat_static','sat_detail') }
        SatCompact { 'sat_compact' }
        SatStatic { 'sat_static' }
        SatDetail { 'sat_detail' }
        Data { @('data','data_compact') }
        DataCartridge { 'data' }
        DataCompact { 'data_compact' }
        All { @('sat_compact','sat_static','sat_detail','data','data_compact') }
        default { throw "Unknown bank: $item" }
    }
    foreach ($id in $items) { if (-not $banks.Contains($id)) { $banks.Add($id) } }
}
$order = @('sat_compact','sat_static','sat_detail','data','data_compact') | Where-Object { $banks.Contains($_) }
if ($IncludeAcceptance -and (-not $Verify -or $Tier -ne 'Full' -or $Target -ne 'Laptop' -or -not ($banks.Contains('sat_compact') -and $banks.Contains('sat_static') -and $banks.Contains('sat_detail')))) {
    throw '-IncludeAcceptance requires full laptop verification of all SAT banks.'
}
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$project = Join-Path $root 'the-bunker-game'
$results = Join-Path $root 'benchmarks\results'
if (-not $GodotExe) {
    $paths = @(Get-Process -Name 'Godot*' -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Path } catch {} } | Where-Object { $_ } | ForEach-Object { $_ -replace '_console\.exe$','.exe' } | Sort-Object -Unique)
    if ($paths.Count -eq 1) { $GodotExe = $paths[0] }
    else {
        $command = Get-Command godot.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) { $GodotExe = $command.Source }
    }
}
if (-not $GodotExe) { throw 'Specify -GodotExe or leave a single Godot editor open for discovery.' }
$GodotExe = (Resolve-Path -LiteralPath $GodotExe).Path
# Launch the engine directly, matching the graphical benchmark runner.
if ($GodotExe -match '_console\.exe$') {
    $GodotExe = $GodotExe -replace '_console\.exe$','.exe'
    if (-not (Test-Path -LiteralPath $GodotExe -PathType Leaf)) { throw 'Specify the non-console Godot executable.' }
}
Write-Host "Using Godot: $GodotExe"
if ($Generate -or $Import -or -not (Test-Path -LiteralPath (Join-Path $project '.godot\imported') -PathType Container)) {
    Write-Warning 'Generation/import writes the current project import cache. Close other editors running this project before continuing; use -GodotExe explicitly.'
}
$stamp = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH-mm-ss')
$session = Join-Path $results ("bake_runner_{0}_{1}" -f $stamp,$PID)
New-Item -ItemType Directory -Path $session -Force | Out-Null
$summary = [ordered]@{
    protocol = 'bake-runner-v1'; complete = $false; target = $Target; tier = $Tier
    palette = $Palette; banks = @($order); generated = [bool]$Generate
    preflight_only = [bool]$Preflight; saved_pacing = [bool]$SavedPacing
    stages = @(); error = ''
}
$oldRunId = [Environment]::GetEnvironmentVariable('MERIDIAN_BAKE_RUN_ID','Process')
function Write-Summary {
    $summary | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $session 'summary.json') -Encoding UTF8
}
function Assert-BakeManifest($doc,[string]$Name,[string]$ManifestPath,[int]$ExpectedCases,[string]$ExpectedTier) {
    $caseCount = @($doc.cases).Count
    if (-not $doc.complete) { throw "Incomplete diagnostic: $Name ($($ManifestPath))" }
    $errorProp = $doc.PSObject.Properties['error']
    if ($errorProp -and $errorProp.Value) { throw "Diagnostic reported: $($errorProp.Value)" }
    if ($ExpectedCases -ge 0 -and $caseCount -ne $ExpectedCases) { throw "Unexpected matrix size: $($caseCount), expected $ExpectedCases" }
    if ($ExpectedCases -ge 0) {
        if ($doc.bake_tier -ne $ExpectedTier.ToLowerInvariant() -or [bool]$doc.full_matrix -ne ($ExpectedTier -eq 'Full')) { throw 'Manifest tier mismatch' }
    }
    foreach ($case in @($doc.cases)) {
        $passed = $case.PSObject.Properties['passed']
        $pass = $case.PSObject.Properties['pass']
        if (($passed -and -not $passed.Value) -or ($pass -and -not $pass.Value)) { throw "Failed case in $Name" }
    }
}
function Start-BakeOwnedProcess([string]$Executable,[string]$Arguments,[string]$Directory) {
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $Executable
    $info.Arguments = $Arguments
    $info.WorkingDirectory = $Directory
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $info
    try {
        if (-not $process.Start()) { throw "Unable to start $Executable" }
        $null = $process.Handle
        return $process
    } catch { $process.Dispose(); throw }
}
function Invoke-Stage([string]$Name,[string[]]$Arguments,[bool]$ManifestRequired,[int]$ExpectedCases = -1) {
    $nonce = [Guid]::NewGuid().ToString('N')
    $env:MERIDIAN_BAKE_RUN_ID = $nonce
    $stdout = Join-Path $session ($Name + '.stdout.txt')
    $stderr = Join-Path $session ($Name + '.stderr.txt')
    $godotLog = Join-Path $session ($Name + '.godot.log')
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $row = [ordered]@{ name = $Name; run_id = $nonce; exit_code = $null; elapsed_seconds = 0; manifest = $null; cases = $null; timing = $null; pass = $false }
    Write-Host ""
    Write-Host "[$Name] Starting; keep the game window focused during graphical stages."
    $process = $null
    $outTask = $null
    $errTask = $null
    try {
        $argLine = '--log-file "' + $godotLog + '" ' + ($Arguments -join ' ')
        $process = Start-BakeOwnedProcess $GodotExe $argLine $project
        # Drain both pipes concurrently so verbose diagnostics cannot deadlock.
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $process.Kill()
            $null = $process.WaitForExit(5000)
            throw "Timeout: $Name"
        }
        $process.WaitForExit()
        $row.exit_code = $process.ExitCode
        if ($null -eq $row.exit_code) { throw "Missing Godot exit status: $Name" }
        if ($row.exit_code -ne 0) { throw "Godot exited $($row.exit_code): $Name; inspect $godotLog" }
        if (-not $outTask.Wait(5000) -or -not $errTask.Wait(5000)) { throw "Godot output streams did not close: $Name" }
        [IO.File]::WriteAllText($stdout,$outTask.Result)
        [IO.File]::WriteAllText($stderr,$errTask.Result)
        if (-not (Test-Path -LiteralPath $godotLog -PathType Leaf)) { throw "Missing Godot log: $Name" }
        if ($ManifestRequired) {
            $found = @()
            foreach ($dir in Get-ChildItem -LiteralPath $results -Directory | Where-Object { $_.Name -match '^(sat|data)_.*(bake|acceptance)' }) {
                $path = Join-Path $dir.FullName 'manifest.json'
                if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
                try { $doc = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json } catch { continue }
                $prop = $doc.PSObject.Properties['run_id']
                if ($prop -and $prop.Value -eq $nonce) { $found += @([pscustomobject]@{ path = $path; doc = $doc }) }
            }
            if ($found.Count -ne 1) { throw "Expected one new manifest for $Name; found $($found.Count). Check logs." }
            $doc = $found[0].doc
            $row.manifest = $found[0].path.Substring($root.Length + 1)
            $row.cases = @($doc.cases).Count
            $timing = $doc.PSObject.Properties['timing']
            if ($timing) { $row.timing = $timing.Value }
            Assert-BakeManifest $doc $Name $row.manifest $ExpectedCases $Tier
        }
        if ($Name.EndsWith('_preflight')) {
            # GUI executable may not publish stdout; read explicit engine log.
            $lines = @(Get-Content -LiteralPath $godotLog | Where-Object { $_ -match '^\{"' })
            if ($lines.Count -ne 1) { throw "Missing or ambiguous preflight result: $Name" }
            $proof = $lines[0] | ConvertFrom-Json
            if ($proof.protocol -ne 'bake-preflight-v1' -or -not $proof.pass -or $proof.target -ne $Target.ToLowerInvariant() -or $proof.tier -ne $Tier.ToLowerInvariant()) { throw "Preflight result mismatch: $Name" }
        }
        if (Select-String -LiteralPath @($godotLog,$stdout,$stderr) -Pattern '(^|\s)(SCRIPT ERROR|ERROR):' -Quiet) { throw "Godot reported errors: $Name; inspect stage logs" }
        $row.pass = $true
    } finally {
        $watch.Stop()
        $row.elapsed_seconds = [Math]::Round($watch.Elapsed.TotalSeconds,2)
        $summary.stages += @($row)
        Write-Summary
        if ($process) {
            try {
                if (-not $process.HasExited) { $process.Kill(); $null = $process.WaitForExit(5000) }
                if ($outTask -and $outTask.IsCompleted -and -not $outTask.IsFaulted -and -not $outTask.IsCanceled) { [IO.File]::WriteAllText($stdout,$outTask.Result) }
                if ($errTask -and $errTask.IsCompleted -and -not $errTask.IsFaulted -and -not $errTask.IsCanceled) { [IO.File]::WriteAllText($stderr,$errTask.Result) }
            } finally { $process.Dispose() }
        }
        Write-Host ("[{0}] {1} s | cases {2} | pass {3}" -f $Name,$row.elapsed_seconds,$row.cases,$row.pass)
    }
}
$opts = @("--bake-target=$($Target.ToLowerInvariant())","--bake-tier=$($Tier.ToLowerInvariant())")
if ($Palette) { $opts += "--bake-palette=$Palette" }
$graphical = $opts + @('--bake-auto-exit')
if (-not $SavedPacing) { $graphical += '--bake-uncapped' }
$counts = @{ sat_compact = @(264,42,66); sat_static = @(92,23,23); sat_detail = @(316,33,79); data = @(88,22,22); data_compact = @(192,48,48) }
$column = switch ($Tier) { Full { 0 } Quick { 1 } Regression { 2 } }
try {
    if ($Import -or -not (Test-Path -LiteralPath (Join-Path $project '.godot\imported') -PathType Container)) {
        Invoke-Stage 'initial_import' @('--headless','--path','.','--editor','--import') $false
    }
    # Check every selected bank before spending time in the first graphical
    # verifier. Generation validates each bank after its import instead.
    if (-not $Generate) {
        foreach ($id in $order) {
            Invoke-Stage ($id + '_preflight') (@('--headless','--path','.','--script','res://tests/bake_preflight.gd','--',"--bake-bank=$id") + $opts) $false
        }
    }
    foreach ($id in $order) {
        $stem = switch ($id) { data { 'data_bake' } data_compact { 'data_compact_bake' } default { $id + '_bake' } }
        if ($Generate) {
            Invoke-Stage ($id + '_generate') (@('--path','.',("res://tests/{0}_generate.tscn" -f $stem),'--') + $graphical) $true
            Invoke-Stage ($id + '_import') @('--headless','--path','.','--editor','--import') $false
        }
        if ($Generate) {
            Invoke-Stage ($id + '_preflight') (@('--headless','--path','.','--script','res://tests/bake_preflight.gd','--',"--bake-bank=$id") + $opts) $false
        }
        if (-not $Preflight) {
            Invoke-Stage ($id + '_verify') (@('--path','.',("res://tests/{0}_verify.tscn" -f $stem),'--') + $graphical) $true ($counts[$id][$column])
        }
    }
    if ($IncludeAcceptance) {
        Invoke-Stage 'sat_acceptance' @('--path','.','res://tests/sat_bake_acceptance.tscn','--','--bake-auto-exit') $true
    }
    $summary.complete = $true
} catch {
    $summary.error = $_.Exception.Message
    throw
} finally {
    [Environment]::SetEnvironmentVariable('MERIDIAN_BAKE_RUN_ID',$oldRunId,'Process')
    Write-Summary
    Write-Host "Summary: $session\summary.json"
}
