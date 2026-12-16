# Pure tooling checks. No Godot, GPU, administrator privileges or worktrees.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot 'run_render_comparison.ps1'
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath,[ref]$tokens,[ref]$errors)
if ($errors.Count -ne 0) { throw ($errors | Out-String) }
# Load only pure functions, without executing the runner's desktop startup.
foreach ($name in @('Assert-Report','Get-SharedPlan','Assert-SharedReport','Assert-RepresentationReport','Assert-PrefixCounts','Assert-PrefixReport','Assert-ActivePrefixReport','Assert-ActiveNavigation','Assert-NavigationOnlyReport','Assert-RetainedCoverage','Assert-RetainedProductionReport','Assert-ElectricalCoverage','Assert-RetainedElectricalReport','Get-ProductionDiagnostic','Summarize-Samples','Read-Interval','Find-Report','Start-OwnedProcess','Stop-OwnedProcess','Get-BackendOutcome','Get-ComparisonEnvironment','Get-RenderThreadPlan','Get-RenderThreadEvidence','Assert-RenderThreadCase','Get-ShellPolicyArgument')) {
    $def = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true)
    if ($null -eq $def) { throw "Missing helper: $name" }
    . ([scriptblock]::Create($def.Extent.Text))
}
function Assert-Equal($Actual,$Expected,[string]$Label) {
    if ($Actual -ne $Expected) { throw "$Label expected $Expected; got $Actual" }
}
function Assert-Rejected([scriptblock]$Action,[string]$Label) {
    $rejected = $false
    try { $null = & $Action } catch { $rejected = $true }
    if (-not $rejected) { throw "$Label was accepted" }
}
Assert-Equal (Get-ShellPolicyArgument 'baseline' $true) '--shell-procedural' 'baked comparison baseline'
Assert-Equal (Get-ShellPolicyArgument 'candidate' $true) '--shell-baked' 'baked comparison candidate'
Assert-Equal (Get-ShellPolicyArgument 'baseline' $false) '--shell-procedural' 'ordinary baseline'
Assert-Equal (Get-ShellPolicyArgument 'candidate' $false) '--shell-procedural' 'ordinary candidate'
$logical = 4
$row = [pscustomobject]@{frozen=$true;viewport_timing=$false;advanced_seconds=0;publications=0;wall_us=30000000;sample_start_unix_seconds=100;sample_end_unix_seconds=130}
$report = @{file='test.json'; data=[pscustomobject]@{revision='abc';interrupted=$false;error='';comparisons=@($row);max_fps=0;vsync_actual=0;embedded=$false}}
Assert-Equal (Assert-Report $report 'abc').wall_us 30000000 'valid report'
Assert-Rejected { Assert-Report $report 'different' } 'wrong revision'
$row.publications = 1
Assert-Rejected { Assert-Report $report 'abc' } 'frozen publications'
$row.publications = 0
$report.data.interrupted = $true
Assert-Rejected { Assert-Report $report 'abc' } 'interrupted report'
$report.data.interrupted = $false
function Read-Gpu([int]$GamePid) { return @{available=$false;instances=@();start_unix=102;end_unix=102;error='mock unavailable'} }
$previous = @{unix=100;tick=0L;cpu_ms=100;threads=@{'a'=0;'gone'=10}}
$current = @{unix=101;tick=[Diagnostics.Stopwatch]::Frequency;cpu_ms=1600;threads=@{'a'=900;'new'=500}}
$delta = Read-Interval $previous $current @{Id=12}
Assert-Equal $delta.process_one_core_percent 150 'CPU core scale'
Assert-Equal $delta.process_machine_percent 37.5 'CPU machine scale'
Assert-Equal $delta.threads.Count 1 'unmatched threads excluded'
Assert-Equal $delta.threads[0].one_core_percent 90 'thread usage'
$observations = @(
    @{start_unix=99;end_unix=100.5;duration_ms=1500;process_cpu_ms=9999;threads=@();gpu=@{available=$false;start_unix=100;end_unix=100;instances=@()}},
    @{start_unix=101;end_unix=102;duration_ms=1000;process_cpu_ms=1500;threads=@(@{thread_key='a';cpu_ms=900});gpu=@{available=$true;start_unix=102;end_unix=102.1;instances=@(@{name='engine-A';utilization_percent=80},@{name='engine-B';utilization_percent=30})}},
    @{start_unix=102;end_unix=104;duration_ms=2000;process_cpu_ms=1500;threads=@(@{thread_key='a';cpu_ms=1400});gpu=@{available=$false;start_unix=104;end_unix=104.1;instances=@()}},
    @{start_unix=104;end_unix=105;duration_ms=1000;process_cpu_ms=1000;threads=@();gpu=@{available=$true;start_unix=105;end_unix=105.1;instances=@(@{name='engine-A';utilization_percent=60})}},
    @{start_unix=129;end_unix=131;duration_ms=2000;process_cpu_ms=9999;threads=@();gpu=@{available=$false;start_unix=131;end_unix=131;instances=@()}}
)
$summary = Summarize-Samples $observations $row
Assert-Equal $summary.cpu_intervals 3 'interval clipping'
Assert-Equal $summary.cpu_observed_ms 4000 'weighted duration'
Assert-Equal $summary.process_one_core_percent 100 'weighted process CPU'
Assert-Equal $summary.process_machine_percent 25 'machine utilization'
Assert-Equal $summary.top_threads[0].intervals 2 'thread observation count'
Assert-Equal $summary.gpu_available_intervals 2 'GPU availability'
Assert-Equal $summary.gpu_engines.Count 2 'separate GPU engines'
Assert-Equal ($summary.gpu_engines | Where-Object { $_.instance -eq 'engine-A' }).mean_percent 70 'unavailable GPU interval not counted as zero'
$empty = Summarize-Samples @() $row
Assert-Equal $empty.cpu_intervals 0 'empty sample count'
Assert-Equal $empty.process_one_core_percent $null 'missing CPU not zero'
Assert-Equal $empty.gpu_engines.Count 0 'missing GPU not zero'

$folder = Join-Path ([IO.Path]::GetTempPath()) ('meridian-sampler-test-' + [guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $folder
try {
    $json = Join-Path $folder 'profile_test_123_456.json'
    $txt = [IO.Path]::ChangeExtension($json,'.txt')
    $report.data | Add-Member -NotePropertyName protocol -NotePropertyValue 'comms-etw-frozen-v1'
    $report.data | Add-Member -NotePropertyName process_id -NotePropertyValue 123
    $report.data | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $json
    $launched = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()/1000.0 - 1
    Assert-Equal (Find-Report $folder 123 $launched) $null 'incomplete pair not accepted'
    'complete text' | Set-Content -LiteralPath $txt
    Assert-Equal (Find-Report $folder 123 $launched).data.revision 'abc' 'matching PID report'
    Assert-Equal (Find-Report $folder 124 $launched) $null 'wrong PID rejected'
} finally { Remove-Item -LiteralPath $folder -Recurse -Force }
# Exercise actual Windows process lifecycle, not just synthetic inputs.
# A missing or lost exit status must never be treated as success.
foreach ($expected in @(0,7)) {
    $child = $null
    try {
        $child = Start-OwnedProcess $env:ComSpec "/d /c exit $expected" $PSScriptRoot
        if (-not $child.WaitForExit(10000)) { throw 'Child process exit timed out.' }
        $child.WaitForExit()
        if ($null -eq $child.ExitCode) { throw 'Child exit status is missing.' }
        Assert-Equal $child.ExitCode $expected 'owned process exit code'
    } finally { Stop-OwnedProcess $child }
}
$native = [ordered]@{rendering_method='gl_compatibility';rendering_driver='opengl3';gpu='Intel HD Graphics';gpu_api='OpenGL 4.5';fixture='same';window_size='1366x768'}
$angle = [ordered]@{rendering_method='gl_compatibility';rendering_driver='opengl3_angle';gpu='ANGLE (Intel, D3D11)';gpu_api='OpenGL ES 3.0 (ANGLE)';fixture='same';window_size='1366x768'}
Assert-Equal (Get-BackendOutcome $native 'opengl3') 'matched' 'native backend identity'
Assert-Equal (Get-BackendOutcome $angle 'opengl3_angle') 'matched' 'ANGLE backend identity'
Assert-Equal (Get-BackendOutcome $angle 'opengl3') 'fallback' 'forced fallback rejected'
Assert-Equal (Get-BackendOutcome $native 'opengl3_angle') 'fallback' 'reverse fallback rejected'
$native.gpu = 'llvmpipe'
Assert-Equal (Get-BackendOutcome $native 'opengl3') 'software_adapter' 'software rendering rejected'
$native.gpu = 'ANGLE (Intel)'
Assert-Equal (Get-BackendOutcome $native 'opengl3') 'fallback' 'metadata inconsistency rejected'
$native.gpu = 'Intel HD Graphics'
Assert-Equal (Get-ComparisonEnvironment $native $true) (Get-ComparisonEnvironment $angle $true) 'only driver fields differ across backends'
Assert-Rejected { if ((Get-ComparisonEnvironment $native $false) -ne (Get-ComparisonEnvironment $angle $false)) { throw 'backend fields differ' } } 'strict within group'
$angle.window_size = '1024x600'
Assert-Rejected { if ((Get-ComparisonEnvironment $native $true) -ne (Get-ComparisonEnvironment $angle $true)) { throw 'geometry differs' } } 'cross-backend geometry mismatch'
# Mode-only plan and source-backed pinned startup evidence.
$plan = @(Get-RenderThreadPlan)
Assert-Equal ($plan -join ',') 'safe,separate,separate,safe' 'G8 order'
$common = "Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org" + [Environment]::NewLine + 'CORE API HASH: 12345'
$warning = 'WARNING: The separate rendering thread feature is experimental.'
$start = 'RenderingServerWrapMT: Starting render thread'
$engine = '4.7.2-stable (official)'
$safeEvidence = Get-RenderThreadEvidence $common $engine 'safe'
Assert-Equal $safeEvidence.outcome 'matched' 'safe verbose evidence'
$separateEvidence = Get-RenderThreadEvidence ($common + [Environment]::NewLine + $warning + [Environment]::NewLine + $start) $engine 'separate'
Assert-Equal $separateEvidence.outcome 'matched' 'separate startup evidence'
Assert-Equal (Get-RenderThreadEvidence $common $engine 'separate').outcome 'mismatch' 'fallback to safe rejected'
Assert-Equal (Get-RenderThreadEvidence ($common + [Environment]::NewLine + $warning) $engine 'separate').outcome 'unverified' 'warning only insufficient'
Assert-Equal (Get-RenderThreadEvidence ($common + [Environment]::NewLine + $start) $engine 'separate').outcome 'unverified' 'init marker only insufficient'
Assert-Equal (Get-RenderThreadEvidence '' $engine 'safe').outcome 'unverified' 'missing log not safe'
Assert-Equal (Get-RenderThreadEvidence 'Godot Engine v4.7.2.stable.official.ed1daf0bf' $engine 'safe').outcome 'unverified' 'missing verbose marker not safe'
Assert-Equal (Get-RenderThreadEvidence $common '4.8-stable (official)' 'safe').outcome 'unverified' 'wrong version'
Assert-Equal (Get-RenderThreadEvidence ($common + [Environment]::NewLine + 'SCRIPT ERROR: bad') $engine 'safe').outcome 'unverified' 'engine error rejected'
$case = @{label='g8-1-safe';revision='abc';mode='control';telemetry=$null;environment=$angle;render_thread=$safeEvidence}
$case.render_thread.exit_code = 0
Assert-RenderThreadCase $case 'safe' 'abc'
Assert-Rejected { Assert-RenderThreadCase $case 'separate' 'abc' } 'wrong effective mode'
Assert-Rejected { Assert-RenderThreadCase $case 'safe' 'xyz' } 'wrong revision'
$case.render_thread.exit_code = 1
Assert-Rejected { Assert-RenderThreadCase $case 'safe' 'abc' } 'nonzero shutdown'
$case.render_thread.exit_code = 0
$case.mode = 'sampled'
Assert-Rejected { Assert-RenderThreadCase $case 'safe' 'abc' } 'sampled G8 rejected'
$case.mode = 'control'
$case.environment = $native
Assert-Rejected { Assert-RenderThreadCase $case 'safe' 'abc' } 'unexpected G8 backend'
Write-Host 'Windows render sampler tooling checks passed.'

# Shared-shell plan coverage and strict report acceptance.
Assert-Equal @(Get-SharedPlan 'Quick').Count 6 'quick case count'
Assert-Equal @(Get-SharedPlan 'Standard').Count 24 'standard case count'
Assert-Equal @(Get-SharedPlan 'Full').Count 36 'full steady case count'
Assert-Equal @(Get-SharedPlan 'Data').Count 18 'DATA populated comparison case count'
Assert-Equal @(Get-SharedPlan 'Comms').Count 12 'COMMS screening case count'
$networkFull = @(Get-SharedPlan 'Network')
$networkQuick = @(Get-SharedPlan 'NetworkQuick')
Assert-Equal $networkFull.Count 22 'NETWORK full unchanged'
Assert-Equal $networkQuick.Count 6 'NETWORK Quick count'
$quickIndices = @(0,2,3,4,10,21)
for ($i=0; $i -lt $quickIndices.Count; $i++) {
    foreach ($key in @('page','workload','rate','frozen','omit','repeat')) {
        Assert-Equal $networkQuick[$i][$key] $networkFull[$quickIndices[$i]][$key] "NETWORK Quick exact subset $i / $key"
    }
}
Assert-Equal $networkQuick[5].repeat 2 'NETWORK Quick retains drift control identity'
$networkProfile = @(Get-SharedPlan 'NetworkProfile')
Assert-Equal $networkProfile.Count 3 'NETWORK profile live case count'
for ($i=0; $i -lt 3; $i++) {
    foreach ($key in @('page','workload','rate','frozen','omit','repeat')) {
        Assert-Equal $networkProfile[$i][$key] $networkQuick[$i][$key] "NETWORK profile live subset $i / $key"
    }
}
Assert-Equal (Get-ShellPolicyArgument 'baseline' $false $true) '--shell-baked' 'DATA baseline baked'
Assert-Equal (Get-ShellPolicyArgument 'candidate' $false $true) '--shell-baked' 'DATA candidate baked'
$sharedPlan = @(Get-SharedPlan 'Quick')
$sharedRows = @(foreach ($p in $sharedPlan) {
    [pscustomobject]@{page=$p.page;frozen=$p.frozen;rate=$p.rate;repeat=$p.repeat;wall_us=3000000;frames=100;canvas_samples=6;
        advanced_seconds=$(if ($p.frozen) {0} else {3});publications=$(if ($p.frozen) {0} else {3});
        sample_start_unix_seconds=100;sample_end_unix_seconds=103;shell_geometry=@{buttons=@(1..10)}}
})
$sharedReport = @{file='shared.json';data=[pscustomobject]@{protocol='shared-shell-compare-v1';shared_tier='quick';revision='abc';interrupted=$false;error='';max_fps=0;vsync_actual=0;embedded=$false;
    fixture=@{sample_us=3000000;warmup_us=1000000;case_count=6};comparisons=$sharedRows}}
Assert-Equal @(Assert-SharedReport $sharedReport 'abc' 'Quick').Count 6 'valid shared report'
$sharedRows[0].rate = 5
Assert-Rejected { Assert-SharedReport $sharedReport 'abc' 'Quick' } 'wrong shared rate'
$sharedRows[0].rate = 1
$sharedRows[1].publications = 1
Assert-Rejected { Assert-SharedReport $sharedReport 'abc' 'Quick' } 'frozen shared publication'
$sharedRows[1].publications = 0
Assert-Rejected { Assert-SharedReport $sharedReport 'abc' 'Standard' } 'wrong shared tier'
Write-Host 'Shared-shell benchmark tooling checks passed.'

# A requested baked comparison is not allowed to pass with fallback slots.
foreach ($r in $sharedRows) {
    $r.shell_geometry = @{buttons=@(1..10 | ForEach-Object { @{skin='baked'} });compact=@(1..2 | ForEach-Object { @{skin='baked'} })}
    $r | Add-Member -NotePropertyName shell_geometry_end -NotePropertyValue @{buttons=@(1..10 | ForEach-Object { @{skin='baked'} });compact=@(1..2 | ForEach-Object { @{skin='baked'} })} -Force
}
Assert-Equal @(Assert-SharedReport $sharedReport 'abc' 'Quick' 'baked').Count 6 'full baked coverage'
$sharedRows[0].shell_geometry_end.buttons[0].skin = 'geometry_mismatch'
Assert-Rejected { Assert-SharedReport $sharedReport 'abc' 'Quick' 'baked' } 'baked fallback rejected'

$sharedRows[0].shell_geometry_end.buttons[0].skin = 'baked'
$sharedRows[0].shell_geometry_end.compact[0].skin = 'geometry_mismatch'
Assert-Rejected { Assert-SharedReport $sharedReport 'abc' 'Quick' 'baked' } 'compact fallback rejected'

# DATA report validation preserves the same populated fixture, selection,
# reading mode and bake coverage on both sides.
$dataPlan = @(Get-SharedPlan 'Data')
$dataRows = @(foreach ($p in $dataPlan) {
    $category = switch ($p.page) { data_dashboard { '' } data_browser { 'CORRESPONDENCE' } data_reader { 'DOCUMENTS' } }
    $selection = switch ($p.page) { data_dashboard { '' } data_browser { 'narrative.entertainment.01.v1' } data_reader { 'narrative.sentryguns.entry.v1' } }
    $viewer = if ($p.page -eq 'data_reader') { $selection } else { '' }
    $geometry = @{buttons=@(1..10 | ForEach-Object { @{skin='baked'} });compact=@(1..2 | ForEach-Object { @{skin='baked'} })}
    [pscustomobject]@{page=$p.page;frozen=$p.frozen;rate=$p.rate;repeat=$p.repeat;wall_us=5000000;frames=100;canvas_samples=6;
        advanced_seconds=$(if ($p.frozen) {0} else {5*$p.rate});publications=$(if ($p.frozen) {0} else {5});
        sample_start_unix_seconds=100;sample_end_unix_seconds=105;shell_geometry=$geometry;shell_geometry_end=$geometry;
        data_context=@{archive_records=35;generated=8;category=$category;library_id=$selection;viewer_id=$viewer}}
})
$dataReport = @{file='data.json';data=[pscustomobject]@{protocol='shared-shell-compare-v1';shared_tier='data';revision='abc';interrupted=$false;error='';max_fps=0;vsync_actual=0;embedded=$false;
    fixture=@{sample_us=5000000;warmup_us=1000000;case_count=18;archive_records=35;archive_generated=8;archive_authored=27};comparisons=$dataRows}}
Assert-Equal @(Assert-SharedReport $dataReport 'abc' 'Data' 'baked').Count 18 'valid populated DATA report'
$dataRows[0].data_context.viewer_id = 'wrong'
Assert-Rejected { Assert-SharedReport $dataReport 'abc' 'Data' 'baked' } 'unexpected DATA context'

$commsPlan = @(Get-SharedPlan 'Comms')
Assert-Equal $commsPlan[0].page 'home' 'COMMS HOME reference first'
Assert-Equal $commsPlan[0].sample_us 5000000 'COMMS HOME duration'
Assert-Equal @($commsPlan | Where-Object { $_.frozen }).Count 0 'COMMS screening live only'
$commsRows = @(foreach ($p in $commsPlan) {
    $expectedPage = $p.page; $target = ''
    switch -Wildcard ($p.page) {
        'sat_ctrl_*' { $expectedPage = 'satellite'; $target = 'SAT-' + $p.page.Substring($p.page.Length-2) }
        'sat_data_*' { $expectedPage = 'satellite_data'; $target = 'SAT-' + $p.page.Substring($p.page.Length-2) }
        'hf_link' { $target = 'HF-01' }
        'vhf_link' { $target = 'VHF-01' }
        'catalogue' { $target = 'LEO-017' }
        'network' { $target = 'MERIDIAN' }
        'remote_node' { $target = 'RLY-01' }
    }
    [pscustomobject]@{page=$p.page;frozen=$p.frozen;rate=$p.rate;repeat=$p.repeat;sample_us=$p.sample_us;wall_us=$p.sample_us;frames=100;canvas_samples=6;
        advanced_seconds=($p.sample_us / 1000000);publications=($p.sample_us / 1000000);
        sample_start_unix_seconds=100;sample_end_unix_seconds=(100 + $p.sample_us / 1000000);shell_geometry=@{buttons=@(1..10)};
        comms_context=@{page=$expectedPage;target=$target}}
})
$commsReport = @{file='comms.json';data=[pscustomobject]@{protocol='shared-shell-compare-v1';shared_tier='comms';revision='abc';interrupted=$false;error='';max_fps=0;vsync_actual=0;embedded=$false;
    fixture=@{sample_us=4000000;home_sample_us=5000000;warmup_us=1000000;case_count=12};comparisons=$commsRows}}
Assert-Equal @(Assert-SharedReport $commsReport 'abc' 'Comms').Count 12 'valid COMMS screening report'
$commsRows[0].wall_us = 4000000
Assert-Rejected { Assert-SharedReport $commsReport 'abc' 'Comms' } 'short HOME reference rejected'
$commsRows[0].wall_us = 5000000
$commsRows[3].comms_context.target = 'SAT-02'
Assert-Rejected { Assert-SharedReport $commsReport 'abc' 'Comms' } 'incorrect COMMS terminal rejected'

$commsRows[3].comms_context.target = 'SAT-01'
$commsReport.data.protocol = 'comms-production-screen-v1'
function New-ProductionCoverage {
    return @{valid=$true;shell=@{baked=12;total=12};comms=@{baked=20;total=20};compact=@{valid=$true};sat=@{baked=16;total=16}}
}
foreach ($r in $commsRows) {
    $r | Add-Member -NotePropertyName production_start -NotePropertyValue (New-ProductionCoverage)
    $r | Add-Member -NotePropertyName production_end -NotePropertyValue (New-ProductionCoverage)
}
Assert-Equal @(Assert-SharedReport $commsReport 'abc' 'Comms' '' $true).Count 12 'production COMMS screening report'
Assert-Rejected { Assert-SharedReport $commsReport 'abc' 'Comms' } 'production report not legacy protocol'
$commsRow = $commsRows | Where-Object { $_.page -eq 'communications' } | Select-Object -First 1
$commsRow.production_end.comms.baked = 10
Assert-Rejected { Assert-SharedReport $commsReport 'abc' 'Comms' '' $true } 'missing COMMS bank at end'
$commsRow.production_end.comms.baked = 20

# Same-picture protocol: all eight frozen treatments and a live context.
$repModes = @('live','A','F','G','S','S','G','F','A')
$repPreflight = @()
$repRows = @(for ($i=0; $i -lt $repModes.Count; $i++) {
    $mode = $repModes[$i]
    $frozen = $i -gt 0
    $draws = switch ($mode) { A { 345 } F { 1 } G { 1 } S { 320 } default { 345 } }
    $objects = switch ($mode) { A { 2000 } F { 1 } live { 2000 } default { 1920 } }
    $primitives = switch ($mode) { A { 6000 } F { 2 } live { 6000 } default { 3840 } }
    if ($frozen) { $repPreflight += @{mode=$mode;max_channel_delta=0;counts=@{draws=$draws;objects=$objects;primitives=$primitives}} }
    [pscustomobject]@{page='communications';representation=$mode;frozen=$frozen;rate=1;repeat=$(if ($i -le 4) { 1 } else { 2 });
        sample_us=5000000;wall_us=5000000;frames=100;drawn_frames=100;canvas_samples=6;
        advanced_seconds=$(if ($frozen) { 0 } else { 5 });publications=$(if ($frozen) { 0 } else { 5 });
        sample_start_unix_seconds=100;sample_end_unix_seconds=105;source_parked=($mode -in @('F','G','S'));
        comms_context=@{page='communications';target=''};production_start=(New-ProductionCoverage);production_end=(New-ProductionCoverage);
        max_channel_delta_start=0;max_channel_delta_end=0;canvas_draw_calls_mean=$draws;canvas_draw_calls_max=$draws;
        canvas_objects_mean=$objects;canvas_primitives_mean=$primitives}
})
$repReport = @{file='representation.json';data=[pscustomobject]@{
    protocol='comms-representation-v1';revision='abc';interrupted=$false;error='';max_fps=0;vsync_actual=0;embedded=$false;
    fps_overlay=$false;palette='amber';window_size='(1366, 768)';rendering_driver='opengl3_angle';rendering_method='gl_compatibility';
    gpu='ANGLE (Intel, HD Graphics 505 Direct3D11)';engine='4.7.2-stable (official)';
    fixture=@{sample_us=5000000;warmup_us=1000000;case_count=9};comparisons=$repRows;representation_preflight=$repPreflight;
    reference_counts=@{draws=345;objects=2000;primitives=6000}}}
Assert-Equal @(Assert-RepresentationReport $repReport 'abc').Count 9 'complete representation report'
$repRows[3].canvas_draw_calls_mean = 2
Assert-Rejected { Assert-RepresentationReport $repReport 'abc' } 'grouped draw fragmentation rejected'
$repRows[3].canvas_draw_calls_mean = 1
$repRows[4].max_channel_delta_end = 1
Assert-Rejected { Assert-RepresentationReport $repReport 'abc' } 'split image difference rejected'
$repRows[4].max_channel_delta_end = 0
$repRows[8].production_end.shell.baked = 11
Assert-Rejected { Assert-RepresentationReport $repReport 'abc' } 'restored A bake coverage rejected'
$repRows[8].production_end.shell.baked = 12
$repRows[2].source_parked = $false
Assert-Rejected { Assert-RepresentationReport $repReport 'abc' } 'flat source not parked rejected'
Write-Host 'Production COMMS and representation report gates passed.'

# Synthetic receipts exercise validation, not hardware performance.
$prefixRef = @{root=@{draws=342;objects=2008;primitives=5921};whole=@{draws=342;objects=2008;primitives=5921}}
$prefixOmit = @{draws=180;objects=1000;primitives=3000}
$prefixChild = @{draws=162;objects=1008;primitives=2921}
function New-PrefixCounters([string]$Mode,[bool]$Updated) {
    $root = if ($Mode -eq 'A') { $prefixRef.root } elseif ($Mode -eq 'O') { $prefixOmit } else { @{draws=181;objects=1001;primitives=3002} }
    $extra = if ($Updated) { $prefixChild } else { @{draws=0;objects=0;primitives=0} }
    return @{root=$root;child=$extra;updated=$Updated;whole=@{draws=$root.draws+$extra.draws;objects=$root.objects+$extra.objects;primitives=$root.primitives+$extra.primitives}}
}
$prefixModes = @('A','O','C','R','R','C','O','A')
$prefixPreflight = @()
$prefixRows = @(for ($i=0; $i -lt 8; $i++) {
    $mode = $prefixModes[$i]; $refresh = $mode -eq 'R'
    $first = $mode -in @('C','R')
    $delta = if ($mode -eq 'O') { 100 } elseif ($mode -in @('C','R')) { 1 } else { 0 }
    $count = New-PrefixCounters $mode $refresh
    $prefixPreflight += @{mode=$mode;first_delta=$delta;first_counts=(New-PrefixCounters $mode $first);updates=$(if ($first) {1} else {0})}
    [pscustomobject]@{page='communications';backing_mode=$mode;repeat=$(if ($i -lt 4) {1} else {2});rate=1;frozen=$true;
        sample_us=5000000;wall_us=5000000;frames=250;drawn_frames=250;canvas_samples=16;advanced_seconds=0;publications=0;
        sample_start_unix_seconds=100;sample_end_unix_seconds=105;comms_context=@{page='communications'};
        production_start=(New-ProductionCoverage);production_end=(New-ProductionCoverage);fallbacks=0;
        refresh_requests=$(if ($refresh) {250} else {0});refresh_submissions=$(if ($refresh) {250} else {0});
        generation_start=1;generation_end=$(if ($refresh) {251} else {1});max_channel_delta_start=$delta;max_channel_delta_end=$delta;
        root_mean=$count.root;child_mean=$count.child;whole_mean=$count.whole}
})
$prefixReport = @{file='prefix.json';data=[pscustomobject]@{
    protocol='comms-opaque-prefix-v1';revision='abc';interrupted=$false;error='';max_fps=0;vsync_actual=0;embedded=$false;
    fps_overlay=$false;palette='amber';window_size='(1366, 768)';rendering_driver='opengl3_angle';rendering_method='gl_compatibility';
    gpu='ANGLE (Intel, HD Graphics 505 Direct3D11)';engine='4.7.2-stable (official)';
    fixture=@{sample_us=5000000;warmup_us=1000000;case_count=8};comparisons=$prefixRows;backing_preflight=$prefixPreflight;
    backing_reference=$prefixRef;backing_omitted_root=$prefixOmit;backing_child_counts=$prefixChild;
    backing_source=@{shared_world=$true;child_size='(1366, 768)';roots=@('background','fascia','body');items=20};
    isolated_refresh=@{submissions=1;max_delta=0;first_gap_us=20000;following_gap_us=14000;counts=(New-PrefixCounters 'C' $true)};
    selection_check=@{target='HF-01';first_delta=0;settled_delta=0;prefix_delta=25;prefix_changed=$true;first_submissions=1};
    backing_restore=@{max_delta=0;fallbacks=0;mask_restored=$true;child_released=$true;replay_released=$true;root=$prefixRef.root;whole=$prefixRef.whole}}}
Assert-Equal @(Assert-PrefixReport $prefixReport 'abc').Count 8 'complete prefix receipt'
$prefixRows[2].refresh_submissions = 1
Assert-Rejected { Assert-PrefixReport $prefixReport 'abc' } 'unexpected warm-hit refresh rejected'
$prefixRows[2].refresh_submissions = 0
$prefixRows[3].whole_mean.draws -= 1
Assert-Rejected { Assert-PrefixReport $prefixReport 'abc' } 'child work omitted from whole-frame counters rejected'
$prefixRows[3].whole_mean.draws += 1
$prefixRows[3].max_channel_delta_end = 2
Assert-Rejected { Assert-PrefixReport $prefixReport 'abc' } 'refresh pixel mismatch rejected'
$prefixRows[3].max_channel_delta_end = 1
$prefixReport.data.selection_check.first_submissions = 0
Assert-Rejected { Assert-PrefixReport $prefixReport 'abc' } 'stale selection rejected'
$prefixReport.data.selection_check.first_submissions = 1
$prefixReport.data.backing_restore.mask_restored = $false
Assert-Rejected { Assert-PrefixReport $prefixReport 'abc' } 'mask teardown mismatch rejected'
Write-Host 'Opaque-prefix report gates passed.'

# G4 controlled receipt; synthetic data only for acceptance logic.
$activeRows = @(for ($group=0; $group -lt 4; $group++) {
    $mode = @('A','C','C','A')[$group]
    $repeat = if ($group -lt 2) {1} else {2}
    $workloads = if ($repeat -eq 1) { @('idle','traffic1','traffic5') } else { @('traffic5','traffic1','idle') }
    foreach ($workload in $workloads) {
        $rate = if ($workload -eq 'traffic5') {5} else {1}
        $traffic = $workload -ne 'idle'
        $refresh = if ($mode -eq 'C') {5} else {0}
        $queries = if ($traffic) {2} else {0}
        [pscustomobject]@{page='communications';backing_mode=$mode;workload=$workload;repeat=$repeat;rate=$rate;frozen=$false;
            sample_us=5000000;wall_us=5000000;frames=250;drawn_frames=250;canvas_samples=16;advanced_seconds=5*$rate;
            publications=5*$rate+$queries;query_commands=$queries;state_digest=('a'*64);fallbacks=0;
            refresh_submissions=$refresh;dirty_gaps=@{count=$refresh};following_gaps=@{count=$refresh};hit_gaps=@{count=250-2*$refresh};
            active_frames=$(if ($traffic) {100} else {0});moving_frames=$(if ($traffic) {99} else {0});
            active_gaps=@{count=$(if ($traffic) {100} else {0})};pulse_frames=@{'HF-01'=40;'VHF-01'=40};
            root_draws_mean=205;child_draws_mean=$(if ($mode -eq 'C') {10} else {0});whole_draws_mean=$(if ($mode -eq 'C') {215} else {205});
            production_start=(New-ProductionCoverage);production_end=(New-ProductionCoverage)}
    }
})
$activeNavigation = @(for ($i=0; $i -lt 4; $i++) {
    @{mode=$(if ($i -lt 2) {'A'} else {'C'});entry=($i%2+1);selected='HF-01';native_first_us=20000;ready_us=30000;
      pointer_first_us=25000;leave_us=20000;first_delta=0;settled_delta=0;capture_us=23000;selection_updates=1}
})
$activeReport = @{file='active.json';data=[pscustomobject]@{
    protocol='comms-active-prefix-v1';revision='abc';interrupted=$false;error='';max_fps=0;vsync_actual=0;embedded=$false;
    fps_overlay=$false;palette='amber';window_size='(1366, 768)';rendering_driver='opengl3_angle';rendering_method='gl_compatibility';
    gpu='ANGLE (Intel, HD Graphics 505 Direct3D11)';engine='4.7.2-stable (official)';
    fixture=@{sample_us=5000000;case_count=12};comparisons=$activeRows;active_navigation=$activeNavigation;
    active_parity=@(@{first_delta=0;second_delta=0;motion_matched=$true;foreground_only_updates=0;real_pulses=@('HF-01','VHF-01')})}}
Assert-Equal @(Assert-ActivePrefixReport $activeReport 'abc').Count 12 'complete active receipt'
$activeRows[4].state_digest = ('b'*64)
Assert-Rejected { Assert-ActivePrefixReport $activeReport 'abc' } 'mismatched active state rejected'
$activeRows[4].state_digest = ('a'*64)
$activeRows[4].moving_frames = 0
Assert-Rejected { Assert-ActivePrefixReport $activeReport 'abc' } 'stationary traffic rejected'
$activeRows[4].moving_frames = 99
$activeReport.data.active_parity[0].foreground_only_updates = 1
Assert-Rejected { Assert-ActivePrefixReport $activeReport 'abc' } 'foreground capture rejected'
$activeReport.data.active_parity[0].foreground_only_updates = 0
$activeNavigation[3].first_delta = 2
Assert-Rejected { Assert-ActivePrefixReport $activeReport 'abc' } 'pointer parity rejected'
$activeNavigation[3].first_delta = 0
$activeReport.data.protocol = 'comms-prefix-navigation-v1'
$activeReport.data | Add-Member -NotePropertyName active_stage -NotePropertyValue 'complete'
$activeReport.data.fixture.case_count = 0
$activeReport.data.comparisons = @()
Assert-NavigationOnlyReport $activeReport 'abc'
$activeNavigation[3].selected = 'SAT-01'
Assert-Rejected { Assert-NavigationOnlyReport $activeReport 'abc' } 'navigation-only wrong selection rejected'
Write-Host 'Active-prefix and navigation-only report gates passed.'

# P3 synthetic receipts exercise the independent gate, not hardware results.
$productionRows = @(foreach ($r in $activeRows) {
    $cached = $r.backing_mode -eq 'C'
    $refresh = if ($cached) {1} else {0}
    $before = @{requested=$cached;attached=$cached;replaying=$cached;lease=3;fallbacks=0;requests=1;confirmed=1;hits=10}
    $after = @{requested=$cached;attached=$cached;replaying=$cached;lease=3;fallbacks=0;requests=(1+$refresh);confirmed=(1+$refresh);hits=$(if ($cached) {259} else {10})}
    [pscustomobject]@{page=$r.page;workload=$r.workload;backing_mode=$r.backing_mode;repeat=$r.repeat;rate=$r.rate;frozen=$false;physics_free_running=$true;
        sample_us=5000000;wall_us=5000000;frames=250;drawn_frames=250;canvas_samples=16;advanced_seconds=5*$r.rate;publications=$r.publications;query_commands=$r.query_commands;
        start_digest=('a'*64);end_digest=$(if ($cached) {'b'*64} else {'c'*64});
        active_us=$(if ($r.workload -eq 'idle') {0} else {2000000});active_frames=$r.active_frames;active_gaps=$r.active_gaps;moving_frames=$r.moving_frames;pulse_frames=$r.pulse_frames;
        refresh_submissions=$refresh;replay_frames=$(if ($cached) {249} else {0});dirty_gaps=@{count=$refresh};following_gaps=@{count=$refresh};
        hit_gaps=@{count=$(if ($cached) {248} else {0})};native_gaps=@{count=$(if ($cached) {0} else {250})};
        root_draws_mean=$r.root_draws_mean;child_draws_mean=$r.child_draws_mean;whole_draws_mean=$r.whole_draws_mean;
        texture_before=50000000;texture_after=50000000;initial_backing=$before;final_backing=$after;
        production_start=(New-ProductionCoverage);production_end=(New-ProductionCoverage)}
})
$productionParity = @(foreach ($mode in @('A','C')) {
    @{mode=$mode;motion=$true;selected='HF-01';command='heater SAT-01 OFF';selection_us=110000;command_us=40000;foreground_updates=0;selection_updates=$(if ($mode -eq 'C') {1} else {0});command_updates=1;
      deltas=@{pose1=0;pose2=0;selection_first=0;selection_settled=0;command_first=0;command_settled=0};coverage=(New-ProductionCoverage)}
})
$productionParity += @{mode='lifecycle';switches=$true;unsafe_fallback=$true;recovered=$true;native_restored=$true;image_present=$true;palette_restored=$true;palette_delta=0;projection_restored=$true;status_row_back=$true;coverage=(New-ProductionCoverage)}
$productionNavigation = @(for ($i=0; $i -lt 4; $i++) {
    @{mode=$(if ($i -lt 2) {'A'} else {'C'});entry=($i%2+1);delta=0;native_first_us=20000;ready_us=40000;leave_us=20000;home_memory=50000000;released_memory=50000000;attached=@{replaying=($i -ge 2)}}
})
$productionReport = @{file='production.json';data=[pscustomobject]@{
    protocol='comms-retained-production-v1';revision='abc';interrupted=$false;error='';production_stage='complete';max_fps=0;vsync_actual=0;embedded=$false;
    fps_overlay=$false;palette='amber';window_size='(1366, 768)';rendering_driver='opengl3_angle';rendering_method='gl_compatibility';
    gpu='ANGLE (Intel, HD Graphics 505 Direct3D11)';engine='4.7.2-stable (official)';
    fixture=@{sample_us=5000000;case_count=12};comparisons=$productionRows;production_navigation=$productionNavigation;production_parity=$productionParity}}
Assert-Equal @(Assert-RetainedProductionReport $productionReport 'abc').Count 12 'complete free-running production receipt with different end states'
$productionRows[4].physics_free_running = $false
Assert-Rejected { Assert-RetainedProductionReport $productionReport 'abc' } 'manual timing rejected'
$productionRows[4].physics_free_running = $true
$productionRows[4].final_backing.lease = 4
Assert-Rejected { Assert-RetainedProductionReport $productionReport 'abc' } 'silent reattachment rejected'
$productionRows[4].final_backing.lease = 3
$productionRows[4].start_digest = ('d'*64)
Assert-Rejected { Assert-RetainedProductionReport $productionReport 'abc' } 'unmatched initial state rejected'
$productionRows[4].start_digest = ('a'*64)
$productionParity[1].deltas.command_first = 2
Assert-Rejected { Assert-RetainedProductionReport $productionReport 'abc' } 'first changed frame mismatch rejected'
$productionParity[1].deltas.command_first = 0
$productionParity[2].native_restored = $false
Assert-Rejected { Assert-RetainedProductionReport $productionReport 'abc' } 'unsafe fallback rejected'
$productionParity[2].native_restored = $true
$productionNavigation[3].released_memory++
Assert-Rejected { Assert-RetainedProductionReport $productionReport 'abc' } 'unreleased memory rejected'
$productionNavigation[3].released_memory--
Write-Host 'Production backing report gates passed.'
$electricalReport = $productionReport | ConvertTo-Json -Depth 30 | ConvertFrom-Json
$ed = $electricalReport.data
$ed.protocol = 'electrical-retained-production-v1'
$ed.fixture.case_count = 8
$ed.comparisons = @(for ($i=0; $i -lt 8; $i++) {
    $g = [int][math]::Floor($i/2)
    $repeat = if ($g -lt 2) {1} else {2}
    $w = if ($repeat -eq 1) { @('healthy1','fault5')[$i%2] } else { @('fault5','healthy1')[$i%2] }
    $sourceIndex = 3*$g + $(if ($repeat -eq 1) {if ($w -eq 'healthy1') {1} else {2}} else {if ($w -eq 'healthy1') {1} else {0}})
    $r = $productionRows[$sourceIndex] | ConvertTo-Json -Depth 30 | ConvertFrom-Json
    $r.page = 'electrical'; $r.workload = $w; $r.rate = if ($w -eq 'fault5') {5} else {1}
    $r.start_digest = if ($w -eq 'fault5') {'f'*64} else {'a'*64}
    $r | Add-Member -NotePropertyName particle_max -NotePropertyValue 12
    $r | Add-Member -NotePropertyName fault_frames -NotePropertyValue $(if ($w -eq 'fault5') {50} else {0})
    $r | Add-Member -NotePropertyName fault_transitions -NotePropertyValue $(if ($w -eq 'fault5') {8} else {0})
    $r
})
$ed.production_parity = @(
    @{mode='A';fault_exposed=$true;maintenance=$true;command_us=20000;foreground_updates=0;fault_updates=0;command_updates=0;coverage=$productionParity[0].coverage;deltas=@{flow1=0;flow2=0;command_first=0;command_settled=0;fault_blink=0;maintenance=0}},
    @{mode='C';fault_exposed=$true;maintenance=$true;command_us=20000;foreground_updates=0;fault_updates=0;command_updates=1;coverage=$productionParity[1].coverage;deltas=@{flow1=0;flow2=0;command_first=0;command_settled=0;fault_blink=0;maintenance=0}},
    @{mode='transfer';same_helper=$true;native_restored=$true;delta=0;hits=3;coverage=$productionParity[2].coverage}
)
Assert-Equal @(Assert-RetainedElectricalReport $electricalReport 'abc').Count 8 'complete Electrical production receipt'
$ed.comparisons[1].fault_transitions = 0
Assert-Rejected { Assert-RetainedElectricalReport $electricalReport 'abc' } 'static fault pose rejected'
$ed.comparisons[1].fault_transitions = 8
$ed.production_parity[1].deltas.maintenance = 2
Assert-Rejected { Assert-RetainedElectricalReport $electricalReport 'abc' } 'Electrical maintenance pixel mismatch rejected'
$ed.production_parity[1].deltas.maintenance = 0
$ed.production_parity[2].same_helper = $false
Assert-Rejected { Assert-RetainedElectricalReport $electricalReport 'abc' } 'different helper transfer rejected'
Write-Host 'Electrical backing report gates passed.'
$diagnosticPath = Join-Path ([System.IO.Path]::GetTempPath()) ("p3-log-"+[guid]::NewGuid().ToString()+".txt")
try {
    Assert-Equal @(Get-ProductionDiagnostic $diagnosticPath).Count 0 'absent startup log'
    @('Godot startup','P3 starting timed block: A') | Set-Content -LiteralPath $diagnosticPath
    Assert-Equal @(Get-ProductionDiagnostic $diagnosticPath).Count 0 'normal stage log'
    @('Godot startup','SCRIPT ERROR: Parse Error: Cannot infer type','    at: reload (fixture.gd:404)') | Set-Content -LiteralPath $diagnosticPath
    $diagnostics = @(Get-ProductionDiagnostic $diagnosticPath)
    Assert-Equal $diagnostics.Count 1 'script startup error detected'
    if ($diagnostics[0] -notmatch 'fixture.gd:404') { throw 'Missing stack context in diagnostic' }
} finally { Remove-Item -LiteralPath $diagnosticPath -ErrorAction SilentlyContinue }
Write-Host 'Production startup diagnostic gates passed.'




# Offline baking runner: parse in Windows PowerShell 5.1 and exercise the
# pure manifest gate without launching Godot or requiring a physical display.
$bakeTokens = $null; $bakeErrors = $null
$bakeAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'run_baking.ps1'),[ref]$bakeTokens,[ref]$bakeErrors)
if ($bakeErrors.Count -ne 0) { throw ($bakeErrors | Out-String) }
$bakeDef = $bakeAst.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Assert-BakeManifest'},$true)
if ($null -eq $bakeDef) { throw 'Missing bake manifest validation helper' }
. ([scriptblock]::Create($bakeDef.Extent.Text))
$bakeDoc = [pscustomobject]@{complete=$true;error='';bake_tier='quick';full_matrix=$false;cases=@([pscustomobject]@{passed=$true})}
Assert-BakeManifest $bakeDoc 'example' 'example.json' 1 'Quick'
Assert-Rejected { Assert-BakeManifest $bakeDoc 'example' 'example.json' 2 'Quick' } 'bake missing case'
Assert-Rejected { Assert-BakeManifest $bakeDoc 'example' 'example.json' 1 'Full' } 'bake quick cannot certify full'
$bakeDoc.cases[0].passed = $false
Assert-Rejected { Assert-BakeManifest $bakeDoc 'example' 'example.json' 1 'Quick' } 'bake failed case'
$bakeDoc.cases[0].passed = $true
$bakeDoc.complete = $false
Assert-Rejected { Assert-BakeManifest $bakeDoc 'example' 'example.json' 1 'Quick' } 'bake incomplete report'
Write-Host 'Offline baking runner parser and manifest gate passed'

# Exercise the exact bake launch helper with real Windows process exit codes.
$bakeLaunch = $bakeAst.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Start-BakeOwnedProcess'},$true)
if ($null -eq $bakeLaunch) { throw 'Missing bake process helper' }
. ([scriptblock]::Create($bakeLaunch.Extent.Text))
foreach ($expected in @(0,7)) {
    $bakeChild = $null
    try {
        $bakeChild = Start-BakeOwnedProcess $env:ComSpec "/d /c echo BAKE-TEST & echo BAKE-ERR 1>&2 & exit /b $expected" $PSScriptRoot
        $bakeOut = $bakeChild.StandardOutput.ReadToEndAsync()
        $bakeErr = $bakeChild.StandardError.ReadToEndAsync()
        if (-not $bakeChild.WaitForExit(10000)) { throw 'Bake child exit timed out.' }
        $bakeChild.WaitForExit()
        if ($null -eq $bakeChild.ExitCode) { throw 'Bake child exit status missing.' }
        Assert-Equal $bakeChild.ExitCode $expected 'bake child exit code'
        if (-not $bakeOut.Wait(5000) -or -not $bakeErr.Wait(5000)) { throw 'Bake output did not close.' }
        Assert-Equal ($bakeOut.Result.Trim()) 'BAKE-TEST' 'bake stdout'
        Assert-Equal ($bakeErr.Result.Trim()) 'BAKE-ERR' 'bake stderr'
    } finally { Stop-OwnedProcess $bakeChild }
}
Write-Host 'Offline baking runner owned-process tests passed'

# Direct manifest receipt lookup and exact paired-evidence gate.
foreach ($name in @('Assert-BakeTreatment','Read-BakeManifest','Assert-BakePair')) {
    $def = $bakeAst.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true)
    if ($null -eq $def) { throw "Missing bake helper: $name" }
    . ([scriptblock]::Create($def.Extent.Text))
}
$bakeFolder = Join-Path ([IO.Path]::GetTempPath()) ('meridian-bake-test-' + [guid]::NewGuid().ToString())
try {
    $bankFolder = Join-Path $bakeFolder 'sat_test'
    New-Item -ItemType Directory -Path $bankFolder -Force | Out-Null
    $bakeManifest = Join-Path $bankFolder 'manifest.json'
    $bakeLog = Join-Path $bakeFolder 'test.log'
    $ref = [pscustomobject]@{comparison_frames=4;pixel_compare_policy='reference';reference_treatment=$true;run_id='reference';protocol='sat-test';revision='rev';driver='angle';physical='size';logical='logical';projection='projection';bake_tier='quick';selected_palettes=@('amber');pacing=@{max_fps=0};sources=@{file='hash'};cases=@([pscustomobject]@{passed=$true;first_max_delta=1;settled_max_delta=1;outside_exact=$true})}
    $ref | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $bakeManifest -Encoding UTF8
    "BAKE_MANIFEST: $bakeManifest" | Set-Content -LiteralPath $bakeLog -Encoding UTF8
    Assert-Equal (Read-BakeManifest $bakeLog $bakeFolder 'reference').doc.run_id 'reference' 'bake receipt exact lookup'
    Assert-Rejected { Read-BakeManifest $bakeLog $bakeFolder 'old' } 'bake receipt wrong nonce'
    Add-Content -LiteralPath $bakeLog "BAKE_MANIFEST: $bakeManifest"
    Assert-Rejected { Read-BakeManifest $bakeLog $bakeFolder 'reference' } 'bake duplicate receipt'
    $cand = $ref | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $cand.comparison_frames=2; $cand.pixel_compare_policy='chunked'; $cand.reference_treatment=$false; $cand.run_id='candidate'
    $ref = $ref | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    Assert-BakePair $ref $cand
    $cand.cases[0].settled_max_delta = 0
    Assert-Rejected { Assert-BakePair $ref $cand } 'paired case delta changed'
    $cand.cases[0].settled_max_delta = 1
    $cand.revision = 'other'
    Assert-Rejected { Assert-BakePair $ref $cand } 'paired revision changed'
} finally { Remove-Item -LiteralPath $bakeFolder -Recurse -Force }
Write-Host 'Offline baking receipt and paired evidence tests passed'
