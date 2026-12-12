# Interactive Windows offline-baking runner; uses the current checkout.
# No preference edits, source rewriting, evidence-based skips or parallel captures.
[CmdletBinding()]
param(
    [string[]]$Bank = @('Sat'),
    [switch]$Verify,
    [switch]$Generate,
    [switch]$Preflight,
    [switch]$Probe,
    [ValidateSet('Full','Quick','Regression')][string]$Tier = 'Full',
    [ValidateSet('amber','phosphor','spacecraft_blue','avionics_white')][string]$Palette,
    [ValidateSet('Laptop','Desktop')][string]$Target = 'Laptop',
    [switch]$IncludeAcceptance,
    [switch]$SavedPacing,
    [ValidateSet(2,4)][int]$SettleFrames = 4,
    [ValidateSet('Reference','Chunked')][string]$PixelCompare = 'Chunked',
    [switch]$CompareTooling,
    [switch]$Import,
    [string]$GodotExe,
    [ValidateRange(60,3600)][int]$TimeoutSeconds = 1200
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Use an interactive Windows desktop. The underlying F6 scenes and headless preflight are cross-platform.' }
if (([int][bool]$Verify + [int][bool]$Generate + [int][bool]$Preflight + [int][bool]$Probe) -ne 1) { throw 'Choose exactly one of -Verify, -Generate, -Preflight, or -Probe.' }
if ($Generate -and $Tier -ne 'Full') { throw 'Generation must use the complete palette/state matrix.' }
if (($Tier -eq 'Regression') -ne [bool]$Palette) { throw '-Palette is required only with -Tier Regression.' }
$selected = @($Bank | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() })
$banks = [System.Collections.Generic.List[string]]::new()
foreach ($item in $selected) {
    $items = switch ($item) {
        CommsStatic { 'comms_static' }
        CommsCompact { 'comms_compact' }
        CommsAnnunciator { 'comms_annunciator' }
        Comms { 'comms_static' }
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
$order = @('sat_compact','sat_static','sat_detail','data','data_compact','comms_static','comms_compact','comms_annunciator') | Where-Object { $banks.Contains($_) }
if ($Probe -and ($banks.Count -ne 1 -or (-not $banks.Contains('comms_static') -and -not $banks.Contains('comms_compact') -and -not $banks.Contains('comms_annunciator')))) { throw '-Probe supports one COMMS bank only.' }
$shortSettling = $SettleFrames -ne 4
if (($shortSettling -or $CompareTooling) -and (-not $Verify -or $IncludeAcceptance)) { throw 'Experimental settling and paired comparisons are verification-only, without production acceptance.' }
if ($CompareTooling -and ($banks.Contains('comms_compact') -or $banks.Contains('comms_annunciator'))) { throw 'COMMS compact canvas snapshots are not suitable for exact paired tooling reports.' }
if ($CompareTooling -and ($shortSettling -or $PSBoundParameters.ContainsKey('PixelCompare') -or $banks.Contains('data'))) { throw 'Paired tooling comparison requires default treatment options and SAT or DataCompact banks (not DataCartridge).' }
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
    preflight_only = [bool]$Preflight; probe_only = [bool]$Probe; saved_pacing = [bool]$SavedPacing
    compare_tooling = [bool]$CompareTooling; comparison_frames = $SettleFrames; pixel_compare_policy = $PixelCompare.ToLowerInvariant()
    stages = @(); pairs = @(); error = ''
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
function Assert-BakeTreatment($doc,[int]$Frames,[string]$Pixels) {
    if ($doc.comparison_frames -ne $Frames -or $doc.pixel_compare_policy -cne $Pixels -or [bool]$doc.reference_treatment -ne ($Frames -eq 4 -and $Pixels -eq 'reference')) { throw 'Diagnostic treatment mismatch' }
}
function Read-BakeManifest([string]$GodotLog,[string]$Results,[string]$Nonce) {
    # Use the exact completed-run receipt, not a scan of all historical reports.
    $lines = @(Get-Content -LiteralPath $GodotLog -Encoding UTF8 | Where-Object { $_ -match '^BAKE_MANIFEST: ' })
    if ($lines.Count -ne 1) { throw "Expected one final manifest receipt; found $($lines.Count): $GodotLog" }
    $path = [IO.Path]::GetFullPath($lines[0].Substring('BAKE_MANIFEST: '.Length).Trim())
    $base = [IO.Path]::GetFullPath($Results).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if (-not $path.StartsWith($base,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($path) -ne 'manifest.json' -or [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($path)) -ne $base.TrimEnd([IO.Path]::DirectorySeparatorChar)) { throw "Unexpected manifest path: $path" }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing manifest: $path" }
    $doc = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($doc.run_id -cne $Nonce) { throw "Manifest nonce mismatch: $path" }
    return [pscustomobject]@{path=$path;doc=$doc}
}
function Assert-BakePair($Reference,$Candidate) {
    Assert-BakeTreatment $Reference 4 'reference'
    Assert-BakeTreatment $Candidate 2 'chunked'
    if ($Reference.run_id -ceq $Candidate.run_id) { throw 'Paired reports must be independent invocations' }
    foreach ($key in @('protocol','revision','driver','physical','logical','projection','bake_tier','selected_palettes','pacing','sources')) {
        $a = ConvertTo-Json -InputObject $Reference.$key -Depth 100 -Compress
        $b = ConvertTo-Json -InputObject $Candidate.$key -Depth 100 -Compress
        if ($a -cne $b) { throw "Paired report environment mismatch: $key" }
    }
    $a = ConvertTo-Json -InputObject $Reference.cases -Depth 100 -Compress
    $b = ConvertTo-Json -InputObject $Candidate.cases -Depth 100 -Compress
    if ($a -cne $b) {
        if (@($Reference.cases).Count -ne @($Candidate.cases).Count) { throw 'Paired case count mismatch' }
        for ($i=0; $i -lt @($Reference.cases).Count; $i++) {
            if ((ConvertTo-Json -InputObject $Reference.cases[$i] -Depth 100 -Compress) -cne (ConvertTo-Json -InputObject $Candidate.cases[$i] -Depth 100 -Compress)) { throw "Paired case evidence differs at index $i (zero-based); inspect both manifests" }
        }
        throw 'Paired case evidence differs'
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
function Invoke-Stage([string]$Name,[string[]]$Arguments,[bool]$ManifestRequired,[int]$ExpectedCases = -1,[int]$ExpectedFrames = 4,[string]$ExpectedPixels = 'reference') {
    $nonce = [Guid]::NewGuid().ToString('N')
    $env:MERIDIAN_BAKE_RUN_ID = $nonce
    $stdout = Join-Path $session ($Name + '.stdout.txt')
    $stderr = Join-Path $session ($Name + '.stderr.txt')
    $godotLog = Join-Path $session ($Name + '.godot.log')
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $row = [ordered]@{ name = $Name; run_id = $nonce; exit_code = $null; elapsed_seconds = 0; process_seconds = $null; output_seconds = $null; manifest_seconds = $null; validation_seconds = $null; diagnostic_seconds = $null; manifest = $null; cases = $null; timing = $null; fixture_breakdown = $null; pass = $false }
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
        $row.process_seconds = $watch.Elapsed.TotalSeconds
        if ($null -eq $row.exit_code) { throw "Missing Godot exit status: $Name" }
        if ($row.exit_code -ne 0) { throw "Godot exited $($row.exit_code): $Name; inspect $godotLog" }
        if (-not $outTask.Wait(5000) -or -not $errTask.Wait(5000)) { throw "Godot output streams did not close: $Name" }
        [IO.File]::WriteAllText($stdout,$outTask.Result)
        [IO.File]::WriteAllText($stderr,$errTask.Result)
        if (-not (Test-Path -LiteralPath $godotLog -PathType Leaf)) { throw "Missing Godot log: $Name" }
        $row.output_seconds = $watch.Elapsed.TotalSeconds - $row.process_seconds
        if ($ManifestRequired) {
            $before = $watch.Elapsed.TotalSeconds
            $found = Read-BakeManifest $godotLog $results $nonce
            $doc = $found.doc
            $row.manifest = $found.path.Substring($root.Length + 1)
            $row.cases = @($doc.cases).Count
            $timing = $doc.PSObject.Properties['timing']
            if ($timing) { $row.timing = $timing.Value }
            $fixture = $doc.PSObject.Properties['fixture_breakdown']
            if ($fixture) { $row.fixture_breakdown = $fixture.Value }
            $elapsed = $doc.PSObject.Properties['elapsed_us']
            if ($elapsed) { $row.diagnostic_seconds = [double]$elapsed.Value / 1000000.0 }
            $row.manifest_seconds = $watch.Elapsed.TotalSeconds - $before
        }
        $before = $watch.Elapsed.TotalSeconds
        if ($ManifestRequired) {
            Assert-BakeManifest $doc $Name $row.manifest $ExpectedCases $Tier
            if ($ExpectedCases -ge 0) { Assert-BakeTreatment $doc $ExpectedFrames $ExpectedPixels }
        }
        if ($Name.EndsWith('_preflight')) {
            # GUI executable may not publish stdout; read explicit engine log.
            $lines = @(Get-Content -LiteralPath $godotLog | Where-Object { $_ -match '^\{"' })
            if ($lines.Count -ne 1) { throw "Missing or ambiguous preflight result: $Name" }
            $proof = $lines[0] | ConvertFrom-Json
            if ($proof.protocol -ne 'bake-preflight-v1' -or -not $proof.pass -or $proof.target -ne $Target.ToLowerInvariant() -or $proof.tier -ne $Tier.ToLowerInvariant()) { throw "Preflight result mismatch: $Name" }
        }
        if (Select-String -LiteralPath @($godotLog,$stdout,$stderr) -Pattern '(^|\s)(SCRIPT ERROR|ERROR):' -Quiet) { throw "Godot reported errors: $Name; inspect stage logs" }
        $row.validation_seconds = $watch.Elapsed.TotalSeconds - $before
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
$counts = @{ sat_compact = @(264,42,66); sat_static = @(92,23,23); sat_detail = @(316,33,79); data = @(88,22,22); data_compact = @(192,48,48); comms_static = @(252,15,63); comms_compact = @(308,77,77); comms_annunciator = @(364,91,91) }
$column = switch ($Tier) { Full { 0 } Quick { 1 } Regression { 2 } }
try {
    if ($Import -or -not (Test-Path -LiteralPath (Join-Path $project '.godot\imported') -PathType Container)) {
        Invoke-Stage 'initial_import' @('--headless','--path','.','--editor','--import') $false
    }
    # Check every selected bank before spending time in the first graphical
    # verifier. Generation validates each bank after its import instead.
    if (-not $Generate -and -not $Probe) {
        foreach ($id in $order) {
            Invoke-Stage ($id + '_preflight') (@('--headless','--path','.','--script','res://tests/bake_preflight.gd','--',"--bake-bank=$id") + $opts) $false
        }
    }
    foreach ($id in $order) {
        $stem = switch ($id) { data { 'data_bake' } data_compact { 'data_compact_bake' } default { $id + '_bake' } }
        if ($Probe) {
            $probeCases = if ($id -eq 'comms_annunciator') { if ($Tier -eq 'Full') { 104 } else { 26 } } elseif ($id -eq 'comms_compact') { if ($Tier -eq 'Full') { 44 } else { 11 } } else { $counts[$id][$column] }
            if ($id -eq 'comms_annunciator') { $stem = 'comms_annunciator_cells' }
            Invoke-Stage ($id + '_probe') (@('--path','.',("res://tests/{0}_probe.tscn" -f $stem),'--') + $graphical + @('--bake-settle=4',"--bake-pixels=$($PixelCompare.ToLowerInvariant())")) $true $probeCases 4 ($PixelCompare.ToLowerInvariant())
            continue
        }
        if ($Generate) {
            if ($id -in @('comms_compact','comms_annunciator')) {
                Invoke-Stage 'comms_static_preflight' (@('--headless','--path','.','--script','res://tests/bake_preflight.gd','--','--bake-bank=comms_static') + $opts) $false
            }
            Invoke-Stage ($id + '_generate') (@('--path','.',("res://tests/{0}_generate.tscn" -f $stem),'--') + $graphical + @('--bake-settle=4',"--bake-pixels=$($PixelCompare.ToLowerInvariant())")) $true
            Invoke-Stage ($id + '_import') @('--headless','--path','.','--editor','--import') $false
        }
        if ($Generate) {
            Invoke-Stage ($id + '_preflight') (@('--headless','--path','.','--script','res://tests/bake_preflight.gd','--',"--bake-bank=$id") + $opts) $false
        }
        if (-not $Preflight) {
            $argsBase = @('--path','.',("res://tests/{0}_verify.tscn" -f $stem),'--') + $graphical
            if ($CompareTooling) {
                Invoke-Stage ($id + '_reference') ($argsBase + @('--bake-settle=4','--bake-pixels=reference')) $true ($counts[$id][$column]) 4 'reference'
                $referenceRow = $summary.stages[-1]
                Invoke-Stage ($id + '_candidate') ($argsBase + @('--bake-settle=2','--bake-pixels=chunked')) $true ($counts[$id][$column]) 2 'chunked'
                $candidateRow = $summary.stages[-1]
                $pair = [ordered]@{bank=$id;reference=$referenceRow.manifest;candidate=$candidateRow.manifest;reference_seconds=$referenceRow.elapsed_seconds;candidate_seconds=$candidateRow.elapsed_seconds;reference_diagnostic_seconds=$referenceRow.diagnostic_seconds;candidate_diagnostic_seconds=$candidateRow.diagnostic_seconds;case_match=$false;error=''}
                try {
                    $refDoc = Get-Content -LiteralPath (Join-Path $root $referenceRow.manifest) -Raw -Encoding UTF8 | ConvertFrom-Json
                    $candDoc = Get-Content -LiteralPath (Join-Path $root $candidateRow.manifest) -Raw -Encoding UTF8 | ConvertFrom-Json
                    Assert-BakePair $refDoc $candDoc
                    $pair.case_match = $true
                    Write-Host "[$id] Paired case evidence identical."
                } catch {
                    $pair.error = $_.Exception.Message
                    throw
                } finally {
                    $summary.pairs += @($pair)
                    Write-Summary
                }
            } else {
                Invoke-Stage ($id + '_verify') ($argsBase + @("--bake-settle=$SettleFrames","--bake-pixels=$($PixelCompare.ToLowerInvariant())")) $true ($counts[$id][$column]) $SettleFrames ($PixelCompare.ToLowerInvariant())
            }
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
