# Offline launcher tests. No installer, model download or system repair is run.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../Start.ps1" -Action Plan
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("Phi setup " + [guid]::NewGuid())
try {
    Expand-Sources $testRoot
    $tools = Join-Path $testRoot 'tools'
    foreach ($name in 'Install-Aion.ps1','Install-Media.ps1') {
        $path = Join-Path $tools $name
        $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errors)
        if ($errors) { throw $errors[0] }
        $installer = Get-Content -LiteralPath $path -Raw
        if ($installer.Contains('--hash=')) { throw "pip cannot take --hash directly in $name" }
        $sets = if ($name -eq 'Install-Aion.ps1') { 'aion-webgpu','aion-genai' } else { 'media' }
        foreach ($set in $sets) {
            $file = "$set-requirements.txt"
            $command = @($installer -split "`n" | Where-Object { $_.Contains('$PSScriptRoot/' + $file) })
            if ($command.Count -ne 1 -or !$command[0].Contains("'--require-hashes'") -or !$command[0].Contains("'--requirement'")) {
                throw "Missing hash-checked pip install for $file"
            }
            if (($set -eq 'aion-genai') -ne $command[0].Contains("'--no-deps'")) {
                throw "Unexpected dependency policy for $file"
            }
            $pins = @(Get-Content -LiteralPath (Join-Path $tools $file))
            if (!$pins.Count -or @($pins -cnotmatch '^[\w.\[\]-]+==[\w.]+ --hash=sha256:[a-f0-9]{64}$').Count) {
                throw "Missing or invalid package pin in $file"
            }
        }
    }
    if ($PSVersionTable.PSVersion.Major -lt 7) {
        # Exercise the .NET Framework argument path without invoking real winget.
        $stub = Join-Path $testRoot 'winget.exe'
        Add-Type -OutputAssembly $stub -OutputType ConsoleApplication -TypeDefinition @'
public class WingetStub {
    public static int Main(string[] args) {
        return string.Join(" ", args) == "install --id Microsoft.PowerShell --version 7.6.11.0" ? 0 : 1;
    }
}
'@
        Invoke-LocalProcess $stub @('install','--id','Microsoft.PowerShell','--version','7.6.11.0')
    }
} finally {
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}

if ($PSVersionTable.PSVersion.Major -ge 7) {
    Initialize-PhiAdapter
    $luid='luid_0x00000000_0x12345678'
    $sample="pid_53_${luid}_phys_0_eng_2_engtype_Compute_0"
    $rows=@(
        @{Name=$sample;RunningTime=1}
        @{Name=$sample.Replace('pid_53','pid_530');RunningTime=3}
        @{Name=$sample.Replace('Compute_0','Copy');RunningTime=1}
        @{Name=$sample;RunningTime=0}
    )
    $observed=@(Get-PhiGpuEvidence 53 $rows)
    if ($observed.Count -ne 1 -or $observed[0] -ne $luid) { throw 'Incorrect GPU attribution' }
    $prior=$env:APP_CONTROL_GPU_POLICY
    $oldPort=$env:PHI_V1_MODEL_PORT
    try {
        $env:APP_CONTROL_GPU_POLICY='standalone'
        $env:PHI_V1_MODEL_PORT='8091'
        try { Assert-DirectGpu; throw 'GPU access should be deferred' }
        catch { if ($_.Exception.Message -notlike 'Managed GPU*') {throw} }
        $env:PHI_V1_MODEL_PORT='8080'
        $env:APP_CONTROL_GPU_POLICY='managed'
        try { Invoke-NeuralSplice 'sample'; throw 'NeuralSplice should be deferred' }
        catch { if ($_.Exception.Message -notlike 'Managed GPU*') {throw} }
    } finally {
        $env:APP_CONTROL_GPU_POLICY=$prior
        $env:PHI_V1_MODEL_PORT=$oldPort
    }
}

# A stale client may be diagnosed, but a text request cannot authorize setup.
& {
    $cache='fixture'
    function Test-Path { return $true }
    function Test-PhiMiniCurrent { return $false }
    function Install-PhiWinML { throw 'Unexpected automatic installation' }
    try { Invoke-PhiWinML 'probe' 'cpu'; throw 'Expected explicit setup requirement' }
    catch { if ($_.Exception.Message -notlike 'Windows ML client revision differs*') {throw} }
}

$script:exitCode=0
Show-Availability ([ordered]@{'WinML DirectML'='Failed: example';'WinML CPU'='Passed'})
if ($script:exitCode) {throw 'Confirmed CPU fallback marked as failed'}
Show-Availability ([ordered]@{'WinML DirectML'='Failed: example';'WinML CPU'='Passed';Media='Failed: example'})
if (!$script:exitCode) {throw 'Unrelated failure hidden by fallback'}
$script:exitCode=0
