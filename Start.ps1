#Requires -Version 5.1
# Phi Silica RTX App 1.2.16 | PolyForm Noncommercial 1.0.0
[CmdletBinding()]
param(
 [ValidateSet('Menu','Check','Prereqs','Setup','Full','Ask','Text','Open','Media','Plan','Upgrade','Channels','OCR','Apps','Verify','Test','Settings','RestoreApps','MachineRepair','RestoreSnapshot')][string]$Action='Menu',
 [ValidateSet('Auto','Windows','Phi3','Phi4','NeuralSplice','Aion')][string]$Backend='Auto',
 [ValidateSet('PhiSilica','Phi3','Aion','Media','Phi4','PowerToys','AIDevGallery','FoundryLocal','Copilot','FoundryJS')][string[]]$Models=@('PhiSilica','Phi3','Aion'),
 [switch]$AcceptAionLicense,
 [ValidateSet('generate','summarize','rewrite','structured','table','embed','context','prompt-length','stream')][string]$Operation='generate',
 [string]$Schema, [string]$FollowUp,
 [string]$Prompt,
 [string]$InputFile, [string]$OutputFile, [string]$Mask,
 [ValidateSet('speech','cutout','scale','erase')][string]$Tool,
 [ValidateSet('en','de','fr','it','tr','es')][string]$Language='en',
 [string]$Components,
 [ValidateSet('Auto','dml','cpu')][string]$ComputeBackend='Auto',
 [string]$SnapshotName,
 [ValidateSet('All','Services','Filters','Privacy')][string]$RestoreGroup='All',
 [switch]$PreviewOnly,
 [switch]$RepairDisabled,
 [switch]$Yes
)
$ErrorActionPreference='Stop'
$script:exitCode=0
if ($env:PYTHON_JIT -ne '0') { $env:PYTHON_JIT='1' }
$env:PYTHONPATH=$null
$env:PYTHONHOME=$null
$env:PYTHONNOUSERSITE='1'
if ($Components) {
    if ($PSBoundParameters.ContainsKey('Models')) { throw 'Use either -Models or -Components, not both.' }
    $validComponents=@('PhiSilica','Phi3','Aion','Media','Phi4','PowerToys','AIDevGallery','FoundryLocal','Copilot','FoundryJS')
    $parsed=@($Components.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if (!$parsed.Count -or ($parsed | Where-Object { $_ -notin $validComponents })) { throw 'Invalid component selection.' }
    $Models=$parsed
}
$script:readSnapshot=$null
$script:apiState='Not tested'
$script:windowsAfter=$null
$root=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PhiSilicaRTXApp'
$appName='LocalAI.PhiSilicaRTXApp'
$cache=Join-Path $root 'package-cache'
function Approve([string]$message) {
    if (!$Yes -and (Read-Host "$message [y/N]") -notin @('yes','y','ja','j')) { throw 'Cancelled.' }
}
function Find-Executable([string[]]$Names) {
    foreach ($n in $Names) {
        $resolved=Get-Command $n -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($resolved) { return $resolved.Source }
    }
}
function Assert-DirectGpu {
    if (($null -ne $env:APP_CONTROL_GPU_POLICY -and $env:APP_CONTROL_GPU_POLICY -cne 'standalone') -or $env:PHI_V1_MODEL_PORT -match '^0*8091$') {
        throw 'Managed GPU requires an external reservation. Direct inference deferred.'
    }
}

function Initialize-PhiAdapter {
    if ('PhiAdapterBudget' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PhiAdapterBudget {
    [DllImport("dxgi.dll", ExactSpelling=true)]
    static extern int CreateDXGIFactory1(ref Guid iid, out IntPtr factory);
    [StructLayout(LayoutKind.Sequential)]
    struct Info { public ulong Budget, Usage, AvailableForReservation, Reservation; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct Desc {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=128)] public string Name;
        public uint Vendor, Device, Subsystem, Revision;
        public UIntPtr VideoMemory, SystemMemory, SharedMemory;
        public ulong Luid;
        public uint Flags;
    }
    delegate int EnumAdapter(IntPtr factory, uint index, out IntPtr adapter);
    delegate int GetDesc(IntPtr adapter, out Desc desc);
    delegate int Query(IntPtr adapter, uint node, uint group, out Info info);
    static T Method<T>(IntPtr instance, int slot) where T : Delegate {
        return Marshal.GetDelegateForFunctionPointer<T>(Marshal.ReadIntPtr(Marshal.ReadIntPtr(instance), slot * IntPtr.Size));
    }
    public static string Check(ulong requiredBytes) {
        Guid factoryId = new Guid("770aae78-f26f-4dba-a829-253c83d1b387");
        Guid adapterId = new Guid("645967a4-1392-4310-a798-8053ce3e93fd");
        IntPtr factory=IntPtr.Zero, adapter=IntPtr.Zero, adapter3=IntPtr.Zero;
        try {
            Marshal.ThrowExceptionForHR(CreateDXGIFactory1(ref factoryId, out factory));
            // DirectML default device 0. IDXGIFactory1::EnumAdapters1, IDXGIAdapter1::GetDesc1.
            Marshal.ThrowExceptionForHR(Method<EnumAdapter>(factory,12)(factory,0,out adapter));
            Desc desc;
            Marshal.ThrowExceptionForHR(Method<GetDesc>(adapter,10)(adapter,out desc));
            if ((desc.Flags & 2) != 0) throw new Exception("Software adapter");
            Marshal.ThrowExceptionForHR(Marshal.QueryInterface(adapter,in adapterId,out adapter3));
            // IDXGIAdapter3::QueryVideoMemoryInfo for the local memory segment.
            Info info;
            Marshal.ThrowExceptionForHR(Method<Query>(adapter3,14)(adapter3,0,0,out info));
            if (info.Budget <= info.Usage || info.Budget-info.Usage < requiredBytes)
                throw new Exception("Insufficient local DXGI memory budget");
            return String.Format("luid_0x{0:X8}_0x{1:X8}",desc.Luid>>32,(uint)desc.Luid);
        } finally {
            if(adapter3!=IntPtr.Zero) Marshal.Release(adapter3);
            if(adapter!=IntPtr.Zero) Marshal.Release(adapter);
            if(factory!=IntPtr.Zero) Marshal.Release(factory);
        }
    }
}
'@
}

function Get-PhiGpuEvidence([int]$ProcessId, $Rows) {
    foreach ($row in $Rows) {
        if ($row.Name -match "^pid_${ProcessId}_(luid_0x[0-9a-f]{8}_0x[0-9a-f]{8})_phys_\d+_eng_\d+_engtype_(Compute\w*|3D)$" -and [long]$row.RunningTime -gt 0) {
            $Matches[1]
        }
    }
}

function Invoke-LocalProcess([string]$File, [string[]]$Arguments, [int]$Timeout=240, [string]$ExpectedGpu) {
    $psi=[Diagnostics.ProcessStartInfo]::new($File)
    $psi.UseShellExecute=$false
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        foreach($arg in $Arguments){[void]$psi.ArgumentList.Add($arg)}
    } else {
        # Windows PowerShell 5.1 bootstraps pwsh via winget on .NET Framework.
        # Only fixed, unquoted winget tokens are supported before the handoff.
        if ((Split-Path -Leaf $File) -ne 'winget.exe' -or @($Arguments -notmatch '^[a-zA-Z0-9._-]+$').Count) {
            throw 'Use PowerShell 7 for this command.'
        }
        $psi.Arguments = $Arguments -join ' '
    }
    if (!(Test-Path -LiteralPath $File -PathType Leaf)) { throw 'Missing executable for this step.' }
    $child=[Diagnostics.Process]::Start($psi)
    try {
        $remaining=$Timeout*1000
        if ($ExpectedGpu) {
            $timer=[Diagnostics.Stopwatch]::StartNew()
            $observed=@()
            while (!$child.WaitForExit(350) -and $timer.ElapsedMilliseconds -lt $Timeout*1000) {
                try {
                    $rows=Get-CimInstance -ClassName Win32_PerfRawData_GPUPerformanceCounters_GPUEngine -Filter "Name LIKE 'pid_$($child.Id)[_]%'" -OperationTimeoutSec 2 -ErrorAction Stop
                    if (!$child.HasExited) { $observed+=@(Get-PhiGpuEvidence $child.Id $rows) }
                } catch { break }
            }
            $remaining=[Math]::Max(0, [int]($Timeout*1000-$timer.ElapsedMilliseconds))
            $ids=@($observed | Sort-Object -Unique)
            $script:phiGpuEvidence=if ($ids.Count -eq 1 -and $ids[0] -eq $ExpectedGpu) {
                "observed $ExpectedGpu"
            } elseif ($ids.Count) { "adapter mismatch or ambiguous activity ($($ids -join ', '))" }
            else { 'GPU unverified' }
        }
        if (!$child.WaitForExit($remaining)) {
            if ($PSVersionTable.PSVersion.Major -ge 7) { $child.Kill($true) } else { $child.Kill() }
            throw "$(Split-Path -Leaf $File) timed out after $Timeout s."
        }
        if ($child.ExitCode) { throw "$(Split-Path -Leaf $File) failed with code $($child.ExitCode)." }
    } finally { $child.Dispose() }
}
function Install-WingetPackage([string]$Id) {
    $winget=Find-Executable @('winget.exe')
    if (!$winget) {
        Write-Host 'Repairing Windows Package Manager using the Microsoft WinGet client...'
        Install-Module -Name Microsoft.WinGet.Client -RequiredVersion 1.30.320 -Repository PSGallery -Scope CurrentUser -ErrorAction Stop
        Import-Module Microsoft.WinGet.Client -ErrorAction Stop
        Repair-WinGetPackageManager -ErrorAction Stop
        $winget=Find-Executable @('winget.exe',"$env:LOCALAPPDATA/Microsoft/WindowsApps/winget.exe")
        if (!$winget) { throw 'Windows did not make App Installer available. Retry after Windows Update.' }
    }
    $pins=@{
        'Microsoft.DotNet.SDK.10'='10.0.405';'Microsoft.PowerToys'='0.103.3551'
        'Microsoft.FoundryLocal'='0.14.0.0';'OpenJS.NodeJS.LTS'='26.15.1';'Python.Python.3.14'='3.14.11'
        'Microsoft.EdgeWebView2Runtime'='159.0.4402.72';'Microsoft.VCRedist.2015+.x64'='14.52.37029.0'
        'Microsoft.WindowsAppRuntime.2'='2.7.2';'Microsoft.VCLibs.Desktop.14'='14.0.33728.0'
        'Gyan.FFmpeg.Shared'='9.1';'Microsoft.PowerShell'='7.6.11.0'
    }
    $baseArgs=@('install','--id',$Id,'--exact','--source','winget','--architecture','x64','--accept-package-agreements','--accept-source-agreements','--disable-interactivity')
    if ($pins.ContainsKey($Id)) {
        Write-Host "Installing $Id $($pins[$Id]) via winget (pinned)..." -ForegroundColor Cyan
        try { Invoke-LocalProcess $winget ($baseArgs+@('--version',$pins[$Id])) -Timeout 1200 }
        catch {
            Write-Warning "Pinned version $($pins[$Id]) unavailable for $Id. Retrying with the current winget version."
            Invoke-LocalProcess $winget $baseArgs -Timeout 1200
        }
    } else {
        Write-Host "Installing $Id via winget..." -ForegroundColor Cyan
        Invoke-LocalProcess $winget $baseArgs -Timeout 1200
    }
    $env:Path=[Environment]::GetEnvironmentVariable('Path','Machine')+';'+[Environment]::GetEnvironmentVariable('Path','User')
}
function Show-Status($Kind,$Message,$Color) { Write-Host "$Kind  $Message" -ForegroundColor $Color }
function Test-PhiMiniCurrent([string]$Target) {
    $proj=Join-Path $workspace 'tools/PhiMini/PhiMini.csproj'
    $sourceStamp=(Get-FileHash -LiteralPath "$workspace/tools/PhiMini/Program.cs").Hash+(Get-FileHash -LiteralPath $proj).Hash
    $stampPath=Join-Path $Target 'source-stamp.txt'
    return (Test-Path -LiteralPath "$Target/PhiMini.exe") -and (Test-Path -LiteralPath $stampPath) -and ((Get-Content -LiteralPath $stampPath -Raw).Trim() -eq $sourceStamp)
}
function Install-PhiWinML([switch]$Phi4) {
    if ([Environment]::OSVersion.Version.Build -lt 26100) { throw 'Windows ML setup requires a recent Windows 11 release.' }
    $dotnet=Find-Executable @("$env:ProgramFiles\dotnet\dotnet.exe",'dotnet.exe')
    if (!$dotnet -or !(& $dotnet --list-sdks | Where-Object { $_ -match '^10\.' })) {
        Install-WingetPackage 'Microsoft.DotNet.SDK.10'
        $dotnet=Find-Executable @("$env:ProgramFiles\dotnet\dotnet.exe",'dotnet.exe')
    }
    if (!$dotnet) { throw 'Missing .NET 10 SDK for Windows ML.' }
    $folder=Join-Path $cache $(if ($Phi4){'phi4-mini-winml'}else{'phi3-winml'})
    $label=if ($Phi4){'Phi-4 Mini'}else{'Phi-3 Mini'}
    $weights=Join-Path $folder 'model'
    [void][IO.Directory]::CreateDirectory($weights)
    $target=Join-Path $folder 'bin-1.2'
    $proj=Join-Path $workspace 'tools/PhiMini/PhiMini.csproj'
    $sourceStamp=(Get-FileHash -LiteralPath "$workspace/tools/PhiMini/Program.cs").Hash+(Get-FileHash -LiteralPath $proj).Hash
    $stampOk=Test-PhiMiniCurrent $target
    if (!$stampOk) {
        $publish=Join-Path $workspace 'winml-build'
        Invoke-LocalProcess $dotnet @('publish',$proj,'--configfile',"$workspace/src/NuGet.Config",'-c','Release','-r','win-x64','--nologo','-o',$publish) -Timeout 900
        if (!(Test-Path -LiteralPath "$publish/PhiMini.exe")) { throw 'Windows ML build did not produce the test client.' }
        Set-Content -LiteralPath (Join-Path $publish 'source-stamp.txt') -Value $sourceStamp -Encoding ascii -NoNewline
        if (Test-Path -LiteralPath $target) {
            $oldTarget="$target.old-"+[guid]::NewGuid().ToString('N').Substring(0,8)
            Move-Item -LiteralPath $target -Destination $oldTarget
            Write-Host "Previous Windows ML client kept at $oldTarget"
        }
        Move-Item -LiteralPath $publish -Destination $target
    }
    $manifestName=if ($Phi4){'phi4.json'}else{'files.json'}
    $manifest=Get-Content -LiteralPath "$workspace/tools/PhiMini/$manifestName" -Raw | ConvertFrom-Json
    $curl=Join-Path $env:SystemRoot 'System32/curl.exe'
    foreach ($file in $manifest.files.PSObject.Properties) {
        if ($file.Name -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]*$') { throw 'Invalid model file name.' }
        $dest=Join-Path $weights $file.Name
        $size=[long]$file.Value[0]
        $hash=$file.Value[1]
        if ($hash -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Missing model checksum.' }
        $algo='SHA256'
        $part="$dest.partial"
        if ((Test-Path -LiteralPath $dest) -and (Get-Item -LiteralPath $dest).Length -eq $size -and (Get-FileHash -LiteralPath $dest -Algorithm $algo).Hash -eq $hash) { continue }
        if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($weights)).AvailableFreeSpace -lt $size+1GB) {throw "Insufficient space for Microsoft $label weights."}
        Write-Host "Microsoft $label / $($file.Name)  $size bytes"
        try {
            Invoke-LocalProcess $curl @('--fail','--silent','--show-error','--location','--proto','=https','--proto-redir','=https','--connect-timeout','25','--retry','2','--max-filesize',"$size",'--output',$part,($manifest.base+$file.Name)) -Timeout 1800
            if ((Get-Item -LiteralPath $part).Length -ne $size -or (Get-FileHash -LiteralPath $part -Algorithm $algo).Hash -ne $hash) { throw "Verification failed for $($file.Name)" }
            [IO.File]::Move($part,$dest,$true)
        } finally { if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force } }
    }
}

function Invoke-PhiWinML([string]$Question,[string]$Device,[switch]$Phi4) {
    $location=Join-Path $cache $(if ($Phi4){'phi4-mini-winml'}else{'phi3-winml'})
    $label=if ($Phi4){'Phi-4 Mini'}else{'Phi-3 Mini'}
    $exe=Join-Path $location 'bin-1.2/PhiMini.exe'
    $modelDir=Join-Path $location 'model'
    if (!(Test-Path -LiteralPath $exe) -or !(Test-Path -LiteralPath "$modelDir/model.onnx.data")) {throw "Windows ML client or $label weights missing. Choose this model in Setup."}
    $expectedGpu=''
    $script:phiGpuEvidence='GPU unverified'
    if ($Device -eq 'dml') { Assert-DirectGpu }
    if (!(Test-PhiMiniCurrent (Join-Path $location 'bin-1.2'))) {
        throw 'Windows ML client revision differs. Review the existing provider and choose Setup explicitly to update it.'
    }
    $uid=[guid]::NewGuid().ToString('N')
    $questionFile=Join-Path $workspace "$uid-prompt.txt"
    $reply=Join-Path $workspace "$uid-reply.json"
    try {
        Set-Content -LiteralPath $questionFile -Value $Question -Encoding utf8NoBOM -NoNewline
        if ($Device -eq 'dml') {
            Initialize-PhiAdapter
            $bytes=(Get-Item -LiteralPath "$modelDir/model.onnx.data").Length
            $expectedGpu=[PhiAdapterBudget]::Check($bytes+512MB)
        }
        try { Invoke-LocalProcess $exe @($questionFile,$reply,$Device,$modelDir) -Timeout 240 -ExpectedGpu $expectedGpu }
        catch {
            if (Test-Path -LiteralPath $reply) { throw (Get-Content -Raw -LiteralPath $reply|ConvertFrom-Json).error }
            throw
        }
        $res=Get-Content -LiteralPath $reply -Raw|ConvertFrom-Json
        if (!$res.answer -or $res.mode -ne $Device) {throw 'Empty or unexpected Windows ML response.'}
        $script:answerEngine="$label / Windows ML / $Device"
        if ($Device -eq 'dml') { $script:answerEngine+=" / $script:phiGpuEvidence" }
        return $res.answer.Trim()
    } finally { foreach ($file in $questionFile,$reply) { if (Test-Path -LiteralPath $file) {Remove-Item -LiteralPath $file -Force} } }
}
function Start-PhiText([string]$Question,[switch]$Phi4) {
    $devices=if ($ComputeBackend -eq 'Auto') {@('dml','cpu')} else {@($ComputeBackend)}
    foreach ($device in $devices) {
        try {
            return Invoke-PhiWinML $Question $device -Phi4:$Phi4
        } catch { Write-Warning $_.Exception.Message }
    }
    if ($ComputeBackend -ne 'Auto') {throw "Selected backend unavailable: $ComputeBackend"}
    if ($Phi4) {throw 'Phi-4 Mini failed on DirectML and CPU. Check the model cache and driver.'}
    throw 'Windows ML failed on DirectML and CPU. Retry Setup for Phi-3.'
}
function Test-PhiMini([switch]$Setup,[switch]$Phi4) {
    $previousQuality=$script:phiQuality
    $prefix=if ($Phi4){'Phi-4 Mini / '}else{''}
    $installKey=$prefix+'Windows ML'
    $script:phiQuality=$null
    $query=if ($Phi4){'What is the capital of France?'}else{'What is the capital of France? Reply with a single city name.'}
    if ($Setup) {
        try { Install-PhiWinML -Phi4:$Phi4 } catch { $summary[$installKey]='Failed: '+$_.Exception.Message;Write-Warning $_.Exception.Message }
    }
    $devices=if ($ComputeBackend -eq 'Auto') {@('dml','cpu')} else {@($ComputeBackend)}
    foreach ($device in $devices) {
        $label=if ($device -eq 'dml'){'WinML DirectML'}else{'WinML CPU'}
        $label=$prefix+$label
        Invoke-JobStep $label {
            $answer=Invoke-PhiWinML $query $device -Phi4:$Phi4
            if ([string]::IsNullOrWhiteSpace($answer)) { throw 'No generated tokens.' }
            $repeated=$answer -match '(?i)\b(\p{L}{3,})\1\b'
            $script:phiQuality=if ($answer -match '\bParis\b' -and !$repeated) {'Correct (Paris)'}elseif ($repeated) {'Generated text but repeated words in the smoke test.'}else{'Generated text but missed the reference answer (Paris).'}
            Write-Host "Generated: $script:answerEngine / $script:phiQuality" -ForegroundColor Green
        }
        if ($summary[$label] -eq 'Passed') {
            if ($Phi4) {$script:miniFourQuality=$script:phiQuality;$script:phiQuality=$previousQuality}
            return
        }
        if ($summary[$label] -like 'Failed: Windows ML client or Phi-* weights missing*') {break}
    }
    if ($Phi4 -or $ComputeBackend -ne 'Auto') {$script:phiQuality=$previousQuality;return}
    $script:phiQuality=$previousQuality
}

function Invoke-NeuralSplice([string]$Question) {
    Assert-DirectGpu
    $base='http://127.0.0.1:18092/v1'
    $models=Invoke-RestMethod "$base/models" -NoProxy -MaximumRedirection 0 -TimeoutSec 4
    $ids=@($models.data | Where-Object { $_.id -is [string] -and $_.id.Trim() } | ForEach-Object { $_.id })
    if ($ids.Count -ne 1) {throw 'Select one active model in NeuralSplice.'}
    $body=@{model=$ids[0];messages=@(@{role='user';content=$Question});stream=$false}|ConvertTo-Json -Depth 5 -Compress
    $result=Invoke-RestMethod "$base/chat/completions" -Method Post -NoProxy -MaximumRedirection 0 -TimeoutSec 240 -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
    $answer=$result.choices[0].message.content
    if ($answer -isnot [string] -or !$answer.Trim()) {throw 'No NeuralSplice response.'}
    $script:answerEngine='NeuralSplice'
    return $answer.Trim()
}
function Test-Registered {
    if (!(Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { return $false }
    return [bool](Get-AppxPackage -Name $appName -ErrorAction Stop | Where-Object { $_.Publisher -eq 'CN=LocalAI' -and $_.Status -eq 'Ok' -and [version]$_.Version -ge [version]'1.1.0.0' } | Select-Object -First 1)
}
function Open-Native {
    if (!(Test-Registered)) { throw 'The Windows client is not registered. Run Setup.' }
    $registered=Get-AppxPackage -Name $appName | Where-Object Publisher -eq 'CN=LocalAI' | Select-Object -First 1
    Start-Process "$env:SystemRoot/explorer.exe" -ArgumentList ("shell:AppsFolder\"+$registered.PackageFamilyName+"!Silica")
}
function Setup-Native {
    if ([Environment]::OSVersion.Version.Build -lt 26100) { throw 'Upgrade to stable Windows 11 24H2 or later for this package.' }
    if (@(Test-PrivacyGuard).Count) { throw 'Managed device indicators detected. Bridge registration is skipped; ask your administrator.' }

    if (!(Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) { throw "Windows app package tools are missing. Run Windows Update or repair Windows first." }
    $current=Get-AppxPackage -Name $appName | Where-Object Publisher -eq 'CN=LocalAI' | Select-Object -First 1
    if (!$current -or [version]$current.Version -lt [version]'1.2.6.0' -or !(Test-Registered)) {
        if (!(Get-Command Add-AppxPackage -ErrorAction SilentlyContinue)) { throw 'Windows app registration is unavailable. Try Windows Update on the stable channel.' }
        $dotnet=Find-Executable @("$env:ProgramFiles\dotnet\dotnet.exe",'dotnet.exe')
        if (!$dotnet -or !(& $dotnet --list-sdks | Where-Object { $_ -match '^10\.' })) {
            Install-WingetPackage 'Microsoft.DotNet.SDK.10'
            $dotnet=Find-Executable @("$env:ProgramFiles\dotnet\dotnet.exe",'dotnet.exe')
        }
        if (!$dotnet) { throw '.NET 10 SDK not found after setup.' }
        $project=Join-Path $workspace 'src/PhiRTX.csproj'
        $out=Join-Path $root ("native-"+[guid]::NewGuid().ToString('N'))
        Invoke-LocalProcess $dotnet @('publish',$project,'--configfile',"$workspace/src/NuGet.Config",'-c','Release','-r','win-x64','--nologo','-o',$out) -Timeout 900
        Copy-Item -LiteralPath "$workspace/src/AppxManifest.xml","$workspace/src/Silica.png" -Destination $out
        try { Add-AppxPackage -Register "$out/AppxManifest.xml" -ErrorAction Stop }
        catch {
            if ($_.Exception.Message -match '0x80073CFF') {
                throw '0x80073CFF: Windows blocked test package registration. Review Developer Mode under Settings > System > For developers, restart if pending and retry Phi Silica setup. Managed devices may require IT approval.'
            }
            if ($_.Exception.Message -match '0x80070005') {
                throw '0x80070005: Windows denied package registration. Run Setup from the signed-in desktop. If access remains blocked, check app deployment policy.'
            }
            throw "Windows could not register the test bridge. Check Developer Mode or device policy. $($_.Exception.Message)"
        }
    }
    if (!(Test-Registered)) { throw 'Registration was not verified.' }
    $registered=Get-AppxPackage -Name $appName | Where-Object Publisher -eq 'CN=LocalAI' | Select-Object -First 1
    if ($registered -and $registered.InstallLocation) {
        Get-ChildItem -LiteralPath $root -Directory -Filter 'native-*' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -ne $registered.InstallLocation } |
            ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop } catch { Write-Warning "Old bridge folder kept: $($_.Name)" } }
    }
    $alias=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\PhiSilicaRTXApp.exe'
    if (!(Test-Path -LiteralPath $alias)) { throw 'Windows did not provide the app execution alias.' }
    $registered=Get-AppxPackage -Name $appName | Where-Object Publisher -eq 'CN=LocalAI' | Select-Object -First 1
    if (!$registered -or !(Test-Path -LiteralPath (Join-Path $registered.InstallLocation 'PhiRTX.exe'))) { throw 'Missing native executable after registration.' }
    Invoke-WindowsNativeProbe -Prepare
}

function Get-ChannelAdvice([int]$Build, [bool]$PreviewRequired=$false) {
    if ($Build -lt 26100) { return 'Stable Windows 11 via Windows Update' }
    if ($PreviewRequired) { return 'Phi Silica GPU preview: check the Microsoft Experimental channel requirements first.' }
    return 'Stable Windows Update. A channel change will not add missing hardware.'
}
function Show-Plan {
    if ($Components) {
        $gb=0.0
        $unknown=0
        Write-Host "Target: $root"
        foreach ($model in $Models) {
            $size=switch ($model) {'Phi3'{2.14} 'Phi4'{3.44} default{0}}
            if ($size) {$gb+=$size} else {$unknown++}
            $source=switch ($model) {
                'PhiSilica' {'Windows AI / Windows Update'}
                'Phi3' {'Microsoft Phi-3 Mini / Windows ML'}
                'Phi4' {'Microsoft Phi-4 Mini / Windows ML'}
                'Media' {'Python packages and media files'}
                'Aion' {'Microsoft Preview / license required'}
                default {'External app / separate installer'}
            }
            $amount=if ($size) {"about $size GB"}else{'Size not available in advance'}
            Write-Host "$model · $source · $amount"
        }
        Write-Host "Known model sizes total about $gb GB. Packages with unknown size: $unknown. Allow extra space for runtimes and cache."
        if ($IsWindows) {
            $drive=Get-PSDrive -Name ([IO.Path]::GetPathRoot($root).Substring(0,1)) -ErrorAction SilentlyContinue
            if ($null -ne $drive.Free) {Write-Host ('Free: {0:N1} GiB' -f ($drive.Free/1GB))}
        }
        Write-Host 'System repairs may require administrator privileges and a restart.'
        return
    }
    if ($env:OS -eq 'Windows_NT') {
        $build=[Environment]::OSVersion.Version.Build
        Write-Host "WINDOWS AI SETUP   /   Windows build $build" -ForegroundColor Cyan
        Write-Host "Recommended: $(Get-ChannelAdvice $build)"
    } else {
        Write-Host 'WINDOWS AI SETUP   /   plan only on this system' -ForegroundColor Cyan
        Write-Host 'Recommended: Run setup and the full check on 64-bit Windows 11.'
    }
    Write-Host 'Windows Phi Silica    Windows 11 24H2+ / Windows AI API / actual generation probe'
    Write-Host 'Phi-4 Mini           Optional Windows ML / DirectML, then CPU (3.44 GB download)'
    Write-Host 'Phi-3 Mini           Windows ML / DirectML or CPU'
    Write-Host 'Aion                 Microsoft preview first, then ONNX WebGPU if needed'
    Write-Host 'Phi-3 Windows ML downloads 2.14 GB of Microsoft weights. See https://huggingface.co/microsoft/Phi-3-mini-4k-instruct-onnx for terms.'
    Write-Host 'Media                Speech, image cutout, upscaling and masked erasing'
}
function Get-PhiHardware {
    # No AppX, COM or provider activation on background runspaces.
    $classes='Win32_ComputerSystem','Win32_VideoController'
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        try {
            $classes | ForEach-Object -ThrottleLimit 2 -Parallel {
                $class=$_
                try { $rows=@(Get-CimInstance -ClassName $class -OperationTimeoutSec 10 -ErrorAction Stop) }
                catch { $rows=@() }
                [pscustomobject]@{Class=$class;Rows=$rows}
            }
            return
        } catch { Write-Verbose 'Using serial hardware checks.' }
    }
    foreach($class in $classes){
        [pscustomobject]@{Class=$class;Rows=@(Get-CimInstance -ClassName $class -ErrorAction SilentlyContinue)}
    }
}
function Invoke-PhiCheck {
    # One read-only request. Never carry cached status into install, repair or verification.
    $script:readSnapshot=@{}
    try {
        if ($IsWindows) {
            foreach ($x in Get-PhiHardware) { $script:readSnapshot[$x.Class]=$x.Rows }
            try { $script:readSnapshot.Packages=@(Get-AppxPackage -ErrorAction Stop) }
            catch {Write-Warning $_.Exception.Message}
        }
        Show-Checks
        Show-WindowsSettings -ReportOnly
    } finally { $script:readSnapshot=$null }
}
function Get-PhiPackages {
    if ($script:readSnapshot -and $script:readSnapshot.ContainsKey('Packages')) {return $script:readSnapshot.Packages}
    Get-AppxPackage -ErrorAction Stop
}
function Show-Checks {
    if ($IsWindows) {
        $eps=Get-WinMLPackages;foreach($ep in 'NVIDIA.TRT-RTX','Intel.OpenVINO','ONNX.WebGPU'){Write-Host "$ep installed: $(if ($eps[$ep]){$eps[$ep]}else{'not detected'})"}
        $needs=@(Get-SetupNeeds)
        Write-Host ("Shared prerequisites missing: "+$(if ($needs.Count){$needs -join ', '}else{'none'}))
        foreach ($name in 'PowerToys','AIDevGallery','FoundryLocal','Copilot','FoundryJS') {
            try { Write-Host "$name registered or available: $(Test-OptionalTool $name)" }
            catch {Write-Warning "$name detection: $($_.Exception.Message)"}
        }
    }
    Write-Host 'Native Windows AI, Phi-3 and Aion are evaluated separately.'
    Write-Host 'Read-only check. Package presence alone does not confirm usable inference.'
    if ($IsWindows) {
        Write-Host ('Windows build '+[Environment]::OSVersion.Version.Build)
    } else {
        Write-Host 'Windows build not available: this is not a Windows system.'
    }
    if ($IsWindows) {
        @($script:readSnapshot.Win32_ComputerSystem) | Select-Object @{n='Installed RAM (GiB)';e={[Math]::Round($_.TotalPhysicalMemory/1GB,1)}} | Format-Table | Out-Host
        $accelerator=Get-PnpDevice -Class ComputeAccelerator -PresentOnly -ErrorAction SilentlyContinue
        Write-Host ('Compute accelerator entries: '+@($accelerator).Count+'. Detection is advisory.')
    }
    Show-Plan
    if (!$IsWindows) { return }
    @($script:readSnapshot.Win32_VideoController) | Select-Object Name,DriverVersion | Format-Table -AutoSize | Out-Host
    foreach($pkg in 'Microsoft.WindowsAppRuntime*','Microsoft.Aion*','Microsoft.WindowsWorkload*','MicrosoftWindows.Client.AIX') {
        Get-PhiPackages | Where-Object Name -like $pkg | Select-Object Name,Version,Status | Format-Table -AutoSize | Out-Host
    }
    foreach ($toolName in 'winget.exe','pwsh.exe','dotnet.exe','ffmpeg.exe') {
        Write-Host "$toolName : $(if(Find-Executable @($toolName)){'available'}else{'not detected'})"
    }
    Write-Host ("Windows AI test bridge registered: " + (Test-Registered))
    $mini=Join-Path $cache 'phi3-winml'
    Write-Host "Phi-3 Windows ML client: $(Test-Path -LiteralPath "$mini/bin-1.2/PhiMini.exe")   /   Weights: $(Test-Path -LiteralPath "$mini/model/model.onnx.data")"

}
function Start-ChannelHelper {
    Write-Host 'Recommendation: Stay on Stable when the current build has the API.' -ForegroundColor Cyan
    Write-Host 'For the Phi Silica GPU preview, Microsoft lists Experimental build 26300.8553 or newer, Developer Mode and a supported driver.'
    Write-Host 'Check current availability first: https://learn.microsoft.com/windows/ai/apis/phi-silica'
    Write-Host 'A preview cannot add physical hardware. Some features depend on rollout, drivers, region and edition.'
    Write-Host 'Switching channels may change diagnostic settings and can require a clean installation to return. Review the release notes and back up your data.'
    Write-Host '1  Open Windows Insider settings   2  View OfflineInsiderEnroll on GitHub   Enter  Back'
    switch(Read-Host 'Choose'){
        '1' { Start-Process 'ms-settings:windowsinsider' }
        '2' { Start-Process 'https://github.com/abbodi1406/offlineinsiderenroll' }
    }
}
function Use-Native([string]$Mode,[string]$Text,[string]$JsonSchema,[string]$NextPrompt) {
    if (!(Test-Registered)) { throw 'The Phi Silica test bridge is missing. Use Setup first.' }
    $alias=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\PhiSilicaRTXApp.exe'
    $id=[guid]::NewGuid().ToString('N')
    $job=Join-Path $workspace "$id-in.json"
    $reply=Join-Path $workspace "$id-out.json"
    Set-Content -LiteralPath $job -Value (@{Mode=$Mode;Prompt=$Text;Schema=$JsonSchema;FollowUp=$NextPrompt}|ConvertTo-Json -Compress) -Encoding utf8NoBOM
    Invoke-LocalProcess $alias @('--model-request',$job,$reply) -Timeout 320
    $checks=Get-Content -Raw -LiteralPath $reply | ConvertFrom-Json
    $result=$checks | Where-Object Operation -eq $Mode | Select-Object -Last 1
    if (!($result.Text) -or $result.Status -notin @('Complete','Completed','Success','Ready')) { throw 'Windows AI returned no complete result.' }
    $script:answerEngine="Windows AI / $Mode"
    Write-Host "Windows AI / $Mode" -ForegroundColor Green
    $result.Text
}
function Start-AionText([string]$Text) {
    Assert-DirectGpu
    if ([string]::IsNullOrWhiteSpace($Text)) { throw 'Enter a question.' }
    $nativeClient=Join-Path $cache 'native-client'
    $nativeExe=Join-Path $nativeClient 'AionSmoke.exe'
    if (Test-Path -LiteralPath $nativeExe) {
        try {
            $inputPath=Join-Path $workspace 'aion-request.txt'
            $answerPath=Join-Path $workspace 'aion-reply.json'
            Set-Content -LiteralPath $inputPath -Value $Text -Encoding utf8NoBOM
            Invoke-LocalProcess $nativeExe @($answerPath,$inputPath) -Timeout 260
            $reply=Get-Content -Raw -LiteralPath $answerPath | ConvertFrom-Json
            if (!$reply.passed -or !$reply.answer) { throw 'Aion native returned no answer.' }
            $script:answerEngine='Aion / Microsoft preview'; Write-Host $script:answerEngine -ForegroundColor Green
            $reply.answer
            return
        } catch { Write-Warning $_.Exception.Message }
    }
    $web=Join-Path $cache 'aion-webgpu'
    $exe=Join-Path $web 'venv314/Scripts/python.exe'
    if (!(Test-Path -LiteralPath $exe)) {
        throw 'Aion WebGPU is not installed. Select Aion in Setup first.'
    }
    if ([string]::IsNullOrWhiteSpace($Text)) { throw 'Enter a question.' }
    $req=Join-Path $workspace 'question.txt'
    $result=Join-Path $workspace 'answer.json'
    Set-Content -LiteralPath $req $Text -Encoding utf8NoBOM
    Invoke-LocalProcess $exe @('-P','-s','-B','-X','utf8',"$workspace/tools/AionWebGpu.py","$web/model",$result,$req) -Timeout 240
    $reply=Get-Content -LiteralPath $result -Raw | ConvertFrom-Json
    if (!$reply.passed -or !$reply.answer) { throw 'Aion did not return an answer.' }
    $script:answerEngine='Aion / WebGPU'; Write-Host $script:answerEngine -ForegroundColor Green
    $reply.answer
}
function Invoke-JobStep([string]$Name,[scriptblock]$Work) {
    Write-Host "Testing $Name..." -ForegroundColor Cyan
    try {
        & $Work | Out-Host
        $summary[$Name]='Passed'
    } catch {
        $summary[$Name]='Failed: '+$_.Exception.Message
        Write-Host "$Name failed: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}


function Expand-Sources([string]$Destination) {
    $payload = @{
        'tools/PhiMini/Program.cs' = @'
using Microsoft.ML.OnnxRuntimeGenAI;
using System.Text;
using System.Text.Json;

if (args.Length != 4) return 2;
var mode=args[2];
try {
    using var cleanup = new OgaHandle();
    using var config = new Config(args[3]);
    config.ClearProviders();
    if (mode == "dml") config.AppendProvider("dml");
    else if (mode != "cpu") throw new ArgumentException("Expected dml or cpu.");
    using var model = new Model(config);
    using var tokenizer = new Tokenizer(model);
    using var stream = tokenizer.CreateStream();
    string input = File.ReadAllText(args[0]);
    bool mini4 = new DirectoryInfo(args[3]).Parent?.Name == "phi4-mini-winml";
    string template = mini4 ? "<|user|>" + input + "<|end|><|assistant|>" : "<|user|>\n" + input + "<|end|>\n<|assistant|>\n";
    using var seq = tokenizer.Encode(template);
    if (seq[0].Length > 3700) throw new ArgumentException("Use a shorter test prompt.");
    using var options = new GeneratorParams(model);
    options.SetSearchOption("max_length",seq[0].Length + 128);
    options.SetSearchOption("do_sample",false);
    using var generator = new Generator(model,options);
    generator.AppendTokenSequences(seq);
    var result = new StringBuilder();
    while (!generator.IsDone()) {
        generator.GenerateNextToken();
        string piece = stream.Decode(generator.GetSequence(0)[^1]);
        if (piece.Contains("<|end")) break;
        result.Append(piece);
    }
    string answer = result.ToString().Trim();
    foreach (string marker in new[] { "<|user|>", "<|assistant|>", "<|system|>", "\nInstruction", "\nQuestion:", "\nUser:" }) {
        int cut = answer.IndexOf(marker, StringComparison.OrdinalIgnoreCase);
        if (cut > 0) answer = answer[..cut].Trim();
    }
    if (answer.Length == 0) throw new Exception("No generated text.");
    File.WriteAllText(args[1],JsonSerializer.Serialize(new {answer,mode}));
    return 0;
} catch(Exception e) {
    File.WriteAllText(args[1],JsonSerializer.Serialize(new {error=e.Message,mode}));
    return 1;
}
'@
        'tools/PhiMini/packages.lock.json' = @'
{
  "version": 1,
  "dependencies": {
    "net10.0-windows10.0.26100": {
      "Microsoft.ML.OnnxRuntimeGenAI.WinML": {
        "type": "Direct",
        "requested": "[0.20.0, 0.20.0]",
        "resolved": "0.20.0",
        "contentHash": "SEfYY78ckIf5dDkYjeGwdm1tom34g6/XFoIVRcNevqVNUro42OEgyV/y8earMxcWdYJmgaQ6WKRAZUIYJYOr6g==",
        "dependencies": {
          "Microsoft.ML.OnnxRuntimeGenAI.Managed": "0.20.0",
          "Microsoft.Windows.AI.MachineLearning": "2.1.1"
        }
      },
      "Microsoft.Extensions.AI.Abstractions": {
        "type": "Transitive",
        "resolved": "9.8.0",
        "contentHash": "0++t+lPqX5amr7Kgh+ZFm1C5hhzMmFc5Dhoc6siNZ4sPXxy0pLTFRk+4vHn0hZf7Xe8Y9OoqL2cL4oTdjt8STQ=="
      },
      "Microsoft.ML.OnnxRuntimeGenAI.Managed": {
        "type": "Transitive",
        "resolved": "0.20.0",
        "contentHash": "WS+rm1yo29l/7omfMYL4q/AMh/ubxdOJLh3mCE+sHFSA2v42725/XiDNObbElH596QcLOKZTh742Ek/tzBe/iw==",
        "dependencies": {
          "Microsoft.Extensions.AI.Abstractions": "9.8.0"
        }
      },
      "Microsoft.Windows.AI.MachineLearning": {
        "type": "Transitive",
        "resolved": "2.1.1",
        "contentHash": "A5BbYPLVrcaRJvpwx0nv7aMDOMqR20qaw9EaLcUe9pkSArzKoSk6cilRsSioU+eRa9+HahidBZTegawdswKqIQ==",
        "dependencies": {
          "System.Numerics.Tensors": "9.0.0"
        }
      },
      "System.Numerics.Tensors": {
        "type": "Transitive",
        "resolved": "9.0.0",
        "contentHash": "hyJB4UlpAi19Xr9AXzu2NuagKC4lPfHObNMEAA0HmqFz2rX7wKgzeYzO/jM/eBHDhnUGFFEjk5cOoJaxqg5J4A=="
      }
    },
    "net10.0-windows10.0.26100/win-x64": {
      "Microsoft.ML.OnnxRuntimeGenAI.WinML": {
        "type": "Direct",
        "requested": "[0.20.0, 0.20.0]",
        "resolved": "0.20.0",
        "contentHash": "SEfYY78ckIf5dDkYjeGwdm1tom34g6/XFoIVRcNevqVNUro42OEgyV/y8earMxcWdYJmgaQ6WKRAZUIYJYOr6g==",
        "dependencies": {
          "Microsoft.ML.OnnxRuntimeGenAI.Managed": "0.20.0",
          "Microsoft.Windows.AI.MachineLearning": "2.1.1"
        }
      },
      "Microsoft.Windows.AI.MachineLearning": {
        "type": "Transitive",
        "resolved": "2.1.1",
        "contentHash": "A5BbYPLVrcaRJvpwx0nv7aMDOMqR20qaw9EaLcUe9pkSArzKoSk6cilRsSioU+eRa9+HahidBZTegawdswKqIQ==",
        "dependencies": {
          "System.Numerics.Tensors": "9.0.0"
        }
      }
    }
  }
}
'@
        'tools/PhiMini/PhiMini.csproj' = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <RestorePackagesWithLockFile>true</RestorePackagesWithLockFile>
    <RestoreLockedMode>true</RestoreLockedMode>
    <TargetFramework>net10.0-windows10.0.26100.0</TargetFramework>
    <OutputType>Exe</OutputType>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <PlatformTarget>x64</PlatformTarget>
    <ImplicitUsings>enable</ImplicitUsings>
    <PublishSingleFile>false</PublishSingleFile>
    <SelfContained>false</SelfContained>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.ML.OnnxRuntimeGenAI.WinML" Version="[0.20.0]" />
  </ItemGroup>
</Project>
'@
        'tools/PhiMini/phi4.json' = @'
{
  "base": "https://huggingface.co/microsoft/Phi-4-mini-instruct-onnx/resolve/fc04c8f93df696602fd9f300a30d1bf2e3081347/gpu/gpu-int4-rtn-block-32/",
  "files": {
    "added_tokens.json": [
      249,
      "D4F2ACEB0F20B71DD1F4BCC7E052E4412946BF281840B8F83D39F259571AF486"
    ],
    "special_tokens_map.json": [
      587,
      "AFF38493227D813E29FCF8406E8E90062F1F031AA47D589325E9C31D89AC7CC3"
    ],
    "genai_config.json": [
      1568,
      "3CDBD2FF0B2CDA7829B262CDA331A72B99DAAA758D55BB056BB4D098D22B1140"
    ],
    "config.json": [
      2504,
      "AC65D86061D3D0D704EE2511FD0EB8713EF19EB6EEDBA17C3080A4165D5B933B"
    ],
    "tokenizer_config.json": [
      2960,
      "C565326A315FBE62CDA093A59D298828C8F3F823122661325F41F3BA577A7DEC"
    ],
    "model.onnx": [
      286690,
      "F8FF300B85719F79F1C220C88575626C62CC772A228244A6B96031D1A8D25250"
    ],
    "merges.txt": [
      2418348,
      "856CE61180BB689282EED6B3A6838BB1F438399BE23AEFE9D20EB379791FB4AD"
    ],
    "vocab.json": [
      3910310,
      "6CB65A857824FA6615BB1782D95D882617A8BBCE1DA0317118586B36F39E98BD"
    ],
    "tokenizer.json": [
      15524095,
      "382CC235B56C725945E149CC25F191DA667C836655EFD0857B004320E90E91EA"
    ],
    "model.onnx.data": [
      3413194752,
      "B32F38F9211040B01C1483759CEF7A6CCE28DF9F83B6B8BB91A474575D559D0F"
    ]
  }
}
'@
        'tools/Providers/packages.lock.json' = @'
{
  "version": 1,
  "dependencies": {
    "net10.0-windows10.0.26100": {
      "Microsoft.Windows.AI.MachineLearning": {
        "type": "Direct",
        "requested": "[2.1.1, 2.1.1]",
        "resolved": "2.1.1",
        "contentHash": "A5BbYPLVrcaRJvpwx0nv7aMDOMqR20qaw9EaLcUe9pkSArzKoSk6cilRsSioU+eRa9+HahidBZTegawdswKqIQ==",
        "dependencies": {
          "System.Numerics.Tensors": "9.0.0"
        }
      },
      "System.Numerics.Tensors": {
        "type": "Transitive",
        "resolved": "9.0.0",
        "contentHash": "hyJB4UlpAi19Xr9AXzu2NuagKC4lPfHObNMEAA0HmqFz2rX7wKgzeYzO/jM/eBHDhnUGFFEjk5cOoJaxqg5J4A=="
      }
    },
    "net10.0-windows10.0.26100/win-x64": {
      "Microsoft.Windows.AI.MachineLearning": {
        "type": "Direct",
        "requested": "[2.1.1, 2.1.1]",
        "resolved": "2.1.1",
        "contentHash": "A5BbYPLVrcaRJvpwx0nv7aMDOMqR20qaw9EaLcUe9pkSArzKoSk6cilRsSioU+eRa9+HahidBZTegawdswKqIQ==",
        "dependencies": {
          "System.Numerics.Tensors": "9.0.0"
        }
      }
    }
  }
}
'@
        'tools/Providers/Providers.csproj' = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <RestorePackagesWithLockFile>true</RestorePackagesWithLockFile>
    <RestoreLockedMode>true</RestoreLockedMode>
    <TargetFramework>net10.0-windows10.0.26100.0</TargetFramework>
    <OutputType>Exe</OutputType>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <PlatformTarget>x64</PlatformTarget>
    <ImplicitUsings>enable</ImplicitUsings>
    <PublishSingleFile>false</PublishSingleFile>
    <SelfContained>false</SelfContained>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Microsoft.Windows.AI.MachineLearning" Version="[2.1.1]" />
  </ItemGroup>
</Project>
'@
        'tools/Providers/Program.cs' = @'
using Microsoft.Windows.AI.MachineLearning;

string[] requested = ["NvTensorRTRTXExecutionProvider", "OpenVINOExecutionProvider", "WebGpuExecutionProvider"];
var catalog = ExecutionProviderCatalog.GetDefault().FindAllProviders();
int issues = 0;
foreach (string name in requested)
{
    var provider = catalog.Where(p => p.Name == name)
        .OrderByDescending(p => p.Certification == ExecutionProviderCertification.Certified)
        .ThenByDescending(p => p.ReadyState == ExecutionProviderReadyState.Ready)
        .FirstOrDefault();
    if (provider is null)
    {
        Console.WriteLine($"{name}: not offered on this system");
        continue;
    }
    try
    {
        if (provider.ReadyState != ExecutionProviderReadyState.Ready)
        {
            Console.WriteLine($"{name}: {provider.ReadyState} / preparing through Windows ML...");
            var result = await provider.EnsureReadyAsync();
            if (result.Status != ExecutionProviderReadyResultState.Success)
                throw new InvalidOperationException($"{result.Status}: {result.DiagnosticText}");
        }
        if (provider.ReadyState != ExecutionProviderReadyState.Ready)
            throw new InvalidOperationException($"Windows ML reported {provider.ReadyState}");
        Console.WriteLine($"{name}: ready ({provider.Certification})");
    }
    catch (Exception ex)
    {
        Console.WriteLine($"{name}: {ex.Message}");
        issues++;
    }
}
return issues == 0 ? 0 : 1;
'@
        'tools/FoundryJs/package.json' = @'
{"name":"windows-ai-local-client","private":true,"type":"module","dependencies":{"foundry-local-sdk":"2.5.0","openai":"7.82.1"}}
'@
        'tools/FoundryJs/package-lock.json' = @'
{
  "name": "windows-ai-local-client",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
    "": {
      "name": "windows-ai-local-client",
      "dependencies": {
        "foundry-local-sdk": "2.5.0",
        "openai": "7.82.1"
      }
    },
    "node_modules/adm-zip": {
      "version": "0.6.1",
      "resolved": "https://registry.npmjs.org/adm-zip/-/adm-zip-0.6.1.tgz",
      "integrity": "sha512-Xwrja8nx9e5o2N1my4DsKCeKpdrnACyr1wtbPxBDgGzKzKyE9kRtBFA8mWldI+RVlD7CBZNWY/wQ2+ydwOR6kQ==",
      "license": "MIT",
      "engines": {
        "node": ">=14.0"
      }
    },
    "node_modules/foundry-local-sdk": {
      "version": "2.5.0",
      "resolved": "https://registry.npmjs.org/foundry-local-sdk/-/foundry-local-sdk-2.5.0.tgz",
      "integrity": "sha512-SPGscA5zk1usQZYOD5/662he/v7bZvYsHdg0oXjdPd+h+IwaD696C0Stry1SZUOb1tZVa1UFIvZJRivFbioiOw==",
      "hasInstallScript": true,
      "license": "MIT",
      "dependencies": {
        "adm-zip": "^0.6.0",
        "node-addon-api": "^8.2.2"
      },
      "engines": {
        "node": ">=20"
      }
    },
    "node_modules/node-addon-api": {
      "version": "8.9.2",
      "resolved": "https://registry.npmjs.org/node-addon-api/-/node-addon-api-8.9.2.tgz",
      "integrity": "sha512-VijLXbi3UACN69I0JVXJsX4tjACjNoQDgv2gTF6sx2wWEi8tkSg2eX8p5gSIFi8z2+DL3oHmY6OyKce38SDolg==",
      "license": "MIT",
      "engines": {
        "node": "^18 || ^20 || >= 21"
      }
    },
    "node_modules/openai": {
      "version": "7.82.1",
      "resolved": "https://registry.npmjs.org/openai/-/openai-7.82.1.tgz",
      "integrity": "sha512-wp8iUrN4FgrT591fiB1LRBJ8DA30R3cO2CfCpBoARePYtbtVz4u3jTTqY7q5FRdC2w/ZK8fpRPDBn2ZhjfOEtA==",
      "license": "Apache-2.0",
      "engines": {
        "node": ">=22.0.0"
      },
      "peerDependencies": {
        "@aws-sdk/credential-provider-node": ">=3.972.0 <4",
        "@smithy/hash-node": ">=4.3.0 <5",
        "@smithy/signature-v4": ">=5.4.0 <6",
        "google-auth-library": ">=9.15.1 <12",
        "undici": ">=5 <9",
        "ws": "^8.21.0",
        "zod": "^3.25 || ^4.0"
      },
      "peerDependenciesMeta": {
        "@aws-sdk/credential-provider-node": {
          "optional": true
        },
        "@smithy/hash-node": {
          "optional": true
        },
        "@smithy/signature-v4": {
          "optional": true
        },
        "google-auth-library": {
          "optional": true
        },
        "undici": {
          "optional": true
        },
        "ws": {
          "optional": true
        },
        "zod": {
          "optional": true
        }
      }
    }
  }
}
'@
        'tools/FoundryJs/health.mjs' = @'
import { FoundryLocalManager } from "foundry-local-sdk";
import OpenAI from "openai";
const manager = FoundryLocalManager.create({ appName: "windows-ai-health-test" });
if (typeof manager.getCatalog !== "function" || typeof OpenAI !== "function") {
  throw new Error("Foundry Local or OpenAI client not available");
}
await manager.dispose?.();
console.log("Local SDK loaded. No model or API key required.");
'@
        'tools/PhiMini/files.json' = @'
{"base": "https://huggingface.co/microsoft/Phi-3-mini-4k-instruct-onnx/resolve/5f5f794c1c23c9d5ee142af85df02a6cc52d6945/directml/directml-int4-awq-block-128/", "files": {"added_tokens.json": [306, "f8e5a880c6c563a126d9efacb654e105fc4b66f21e5a540f04436e9487a955fb"], "config.json": [919, "132bb3dca45e641008dce2ba8bbbf3fd877cf8b76a7c18919e0bae1ef13a20ce"], "genai_config.json": [1622, "6fd7debe68ca2ec0ae5b167f310ef073ef4775e0743a0db5c4836659e887060a"], "model.onnx": [2109332, "21e1c8ca461e8affb8344832c0cae22c9125cde31ca8b58e16f4b70cb840d4c6"], "model.onnx.data": [2131292928, "7a08116579987852a8287bef1a4c39441bb151cd25ddba202a6631deaa7b04c1"], "special_tokens_map.json": [599, "810adc6e6c6ef2f56c285ef930d243358a3a9f05e36a01c5a10bafc6fac4609b"], "tokenizer.json": [1937869, "072ab882d6c7192a42f78790945d16c064691321a73251a4b18f6a380f0fbe39"], "tokenizer.model": [499723, "9e556afd44213b6bd1be2b850ebbbd98f5481437a8021afaf58ee7fb1818d347"], "tokenizer_config.json": [3441, "32f66c2bab499baaa8341819ad9a13342f957501ce1e989bcb90853a01336cc0"]}}
'@
        'Media.ps1' = @'
#Requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateSet('speech','cutout','scale','erase')][string]$Action,
    [string]$InputFile, [string]$Mask, [string]$OutputFile,
    [ValidateSet('en','de','fr','es','it','tr')][string]$Language='en'
)
$ErrorActionPreference='Stop'
$cache=$env:PHI_SILICA_APP_CACHE
. "$PSScriptRoot/tools/Install-Media.ps1"
$models=Get-MediaRoot
$exe=Join-Path $models 'env314/Scripts/python.exe'
if (!(Test-Path -LiteralPath $exe)) { throw 'Run Setup with media enabled first.' }
function Select-LocalFile([string]$Path,[string]$Title) {
    if (!$Path) {
        Add-Type -AssemblyName System.Windows.Forms
        $dialog=[System.Windows.Forms.OpenFileDialog]::new()
        try {
            $dialog.Title=$Title
            if ($dialog.ShowDialog() -ne 'OK') { return }
            $Path=$dialog.FileName
        } finally { $dialog.Dispose() }
    }
    $item=Get-Item -LiteralPath $Path
    if ($item -isnot [IO.FileInfo] -or $item.FullName -notmatch '^[a-zA-Z]:' -or
        [IO.DriveInfo]::new($item.Directory.Root.FullName).DriveType -eq 'Network') { throw 'Choose a local file.' }
    return $item.FullName
}
if (!$Action) {
    Write-Host '  Local GPU tools' -ForegroundColor Cyan
    Write-Host '  1  Transcribe audio or video        2  Remove background'
    Write-Host '  3  Enlarge image 2x                 4  Erase a masked object'
    $n=Read-Host '  Choose 1-4 or press Enter to exit'
    if ($n -notmatch '^[1-4]$') { return }
    $Action=@('speech','cutout','scale','erase')[[int]$n-1]
    if ($Action -eq 'speech') {
        $choice=Read-Host '  Spoken language (en, de, fr, es, it, tr). Default is en'
        if ($choice) { $Language=$choice }
    }
}
$src=Select-LocalFile $InputFile 'Select input'
if (!$src) { return }
$ext=if ($Action -eq 'speech') { '.txt' } else { '.png' }
if (!$OutputFile) { $OutputFile=Join-Path ([IO.Path]::GetDirectoryName($src)) ([IO.Path]::GetFileNameWithoutExtension($src)+"-$Action$ext") }
$dest=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile)
if ($dest -notmatch '^[a-zA-Z]:' -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dest)).DriveType -eq 'Network' -or
    [IO.Path]::GetExtension($dest) -ne $ext -or (Test-Path -LiteralPath $dest)) { throw "Choose a new local $ext output file." }
$params=@($models,$Action.ToLowerInvariant(),$src,$dest)
if ($Action -eq 'speech') {
    $ff=Find-MediaDecoder
    if (!$ff) { throw 'FFmpeg is missing.' }
    $params+=@($Language.ToLowerInvariant(),$ff)
} elseif ($Action -eq 'erase') {
    $selection=Select-LocalFile $Mask 'Choose a matching mask. White pixels will be replaced.'
    if (!$selection) { return }
    $params+=$selection
}
& $exe -P -s -B -X utf8 "$PSScriptRoot/tools/media/run.py" @params
if ($LASTEXITCODE) { throw 'Local inference failed.' }
Write-Host "Saved $dest" -ForegroundColor Green
'@
        'src/AppxManifest.xml' = @'
<?xml version="1.0" encoding="utf-8"?>
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
 xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10"
 xmlns:uap5="http://schemas.microsoft.com/appx/manifest/uap/windows10/5"
 xmlns:uap10="http://schemas.microsoft.com/appx/manifest/uap/windows10/10"
 xmlns:rescap="http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities"
 xmlns:systemai="http://schemas.microsoft.com/appx/manifest/systemai/windows10"
 IgnorableNamespaces="uap uap5 uap10 rescap systemai">
  <Identity Name="LocalAI.PhiSilicaRTXApp" Publisher="CN=LocalAI" Version="1.2.6.0" ProcessorArchitecture="x64" />
  <Properties>
    <DisplayName>Phi Silica Test</DisplayName>
    <PublisherDisplayName>Local AI</PublisherDisplayName>
    <Logo>Silica.png</Logo>
  </Properties>
  <Resources><Resource Language="en-US"/></Resources>
  <Dependencies>
    <TargetDeviceFamily Name="Windows.Desktop" MinVersion="10.0.26100.0" MaxVersionTested="10.0.26226.0"/>

  </Dependencies>
  <Applications>
    <Application Id="Silica" Executable="PhiRTX.exe" EntryPoint="Windows.FullTrustApplication">
      <uap:VisualElements DisplayName="Phi Silica Test" Description="Use Phi Silica on supported Windows devices" BackgroundColor="transparent" Square150x150Logo="Silica.png" Square44x44Logo="Silica.png" />
      <Extensions>
        <uap5:Extension Category="windows.appExecutionAlias" EntryPoint="Windows.FullTrustApplication">
          <uap5:AppExecutionAlias><uap5:ExecutionAlias Alias="PhiSilicaRTXApp.exe"/></uap5:AppExecutionAlias>
        </uap5:Extension>
      </Extensions>
    </Application>
  </Applications>
  <Capabilities>
    <rescap:Capability Name="runFullTrust"/>
    <systemai:Capability Name="systemAIModels"/>
  </Capabilities>
</Package>
'@
        'src/NativeModelRequest.cs' = @'
#nullable enable
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Windows.AI.Imaging;
using Microsoft.Windows.AI.Text;
using Microsoft.Windows.AI.Video;
using Windows.Graphics.Imaging;
using Windows.Foundation;
using Windows.Media.Ocr;
using Windows.Storage;

internal static class NativeModelRequest
{
    private const string Capital = "What is the capital of France? Reply with one word.";
    private const string Sample = "The service will close on Friday for maintenance. It will reopen on Monday at 9 AM.";
    private const string Schema = "{\"type\":\"object\",\"properties\":{\"city\":{\"type\":\"string\"}},\"required\":[\"city\"]}";
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true, PropertyNameCaseInsensitive = true };

    internal sealed record Request(string Mode, string Prompt, string[]? Operations, string? Schema, string? FollowUp);
    internal sealed record Check(string Operation, string Status, string? Text = null, int? Chunks = null);

    internal static async Task<int> RunAsync(string requestPath, string resultPath)
    {
        var checks = new List<Check>();
        void Save() => File.WriteAllText(resultPath, JsonSerializer.Serialize(checks, Json));

        try
        {
            var request = JsonSerializer.Deserialize<Request>(File.ReadAllText(requestPath), Json)
                ?? throw new InvalidDataException("A request object is required.");
            if (request.Mode == "ocr")
            {
                checks.Add(await ReadImageAsync(request.Prompt));
                Save();
                return 0;
            }
            if (request.Mode == "capabilities")
            {
                var probes = new (string Name, Func<string> GetState)[] {
                    ("LanguageModel", () => LanguageModel.GetReadyState().ToString()),
                    ("TextRecognizer", () => TextRecognizer.GetReadyState().ToString()),
                    ("ImageDescriptionGenerator", () => ImageDescriptionGenerator.GetReadyState().ToString()),
                    ("ImageObjectExtractor", () => ImageObjectExtractor.GetReadyState().ToString()),
                    ("ImageObjectRemover", () => ImageObjectRemover.GetReadyState().ToString()),
                    ("ImageScaler", () => ImageScaler.GetReadyState().ToString()),
                    ("VideoScaler", () => VideoScaler.GetReadyState().ToString()),
                    ("Windows.Media.Ocr", () => OcrEngine.TryCreateFromUserProfileLanguages() is null ? "NoRecognitionLanguage" : "Ready")
                };
                foreach (var probe in probes)
                {
                    try
                    {
                        checks.Add(await Task.Run(() => ReadAvailability(probe.Name, probe.GetState))
                            .WaitAsync(TimeSpan.FromSeconds(10)));
                    }
                    catch (TimeoutException) { checks.Add(new Check(probe.Name, "Timeout")); }
                    Save();
                }
                return 0;
            }
            try { checks.Add(new Check("GetReadyState", LanguageModel.GetReadyState().ToString())); }
            catch (Exception error) { checks.Add(new Check("GetReadyState", $"0x{error.HResult:X8}", error.Message)); }
            Save();
            if (request.Mode == "status") return 0;

            if (request.Mode == "prepare")
            {
                var stateBefore = LanguageModel.GetReadyState().ToString();
                if (stateBefore == "NotSupportedOnCurrentSystem" || stateBefore == "DisabledByPolicy")
                    throw new InvalidOperationException("Windows AI state: " + stateBefore);
                if (stateBefore == "NotReady")
                {
                    var preparation = await LanguageModel.EnsureReadyAsync().AsTask().WaitAsync(TimeSpan.FromMinutes(15));
                    checks.Add(new Check("EnsureReadyAsync", preparation.Status.ToString()));
                    checks.Add(new Check("GetReadyStateAfter", LanguageModel.GetReadyState().ToString()));
                    Save();
                }
                request = request with { Mode = "generate" };
            }
            using var model = await LanguageModel.CreateAsync().AsTask().WaitAsync(TimeSpan.FromMinutes(2));
            checks.Add(new Check("CreateAsync", "Ready"));
            Save();
            string[] operations = request.Mode == "probe"
                ? request.Operations ?? new[] { "generate", "stream", "structured", "summarize", "rewrite", "table", "embed", "context" }
                : new[] { request.Mode };
            foreach (string operation in operations)
            {
                string prompt = request.Mode == "probe" ? Defaults(operation) : request.Prompt;
                try
                {
                    string? followUp = request.Mode == "probe" ? "What was the project code?" : request.FollowUp;
                    string? schema = request.Mode == "probe" ? Schema : request.Schema;
                    using var cancellation = new CancellationTokenSource();
                    long last = Environment.TickCount64;
                    void Progress()
                    {
                        Interlocked.Exchange(ref last, Environment.TickCount64);
                        // Notify the parent without persisting partial text.
                        try { File.SetLastWriteTimeUtc(resultPath, DateTime.UtcNow); }
                        catch (IOException) { }
                        catch (UnauthorizedAccessException) { }
                    }
                    var pending = operation == "embed"
                        ? Task.Run(() => RunOperation(model, operation, prompt, schema, followUp, cancellation.Token, Progress))
                        : RunOperation(model, operation, prompt, schema, followUp, cancellation.Token, Progress);
                    try
                    {
                        while (!pending.IsCompleted)
                        {
                            await Task.WhenAny(pending, Task.Delay(1000));
                            if (!pending.IsCompleted && Environment.TickCount64 - Interlocked.Read(ref last) >= 150000)
                                throw new TimeoutException();
                        }
                        checks.Add(await pending);
                    }
                    catch (TimeoutException)
                    {
                        try { await cancellation.CancelAsync().WaitAsync(TimeSpan.FromSeconds(2)); }
                        catch { /* The worker still has a hard deadline. */ }
                        throw;
                    }
                }
                catch (TimeoutException)
                {
                    checks.Add(new Check(operation, "Timeout"));
                    Save();
                    // End this worker rather than disposing a model with an in-flight request.
                    Environment.Exit(1);
                }
                catch (Exception error)
                {
                    checks.Add(new Check(operation, $"0x{error.HResult:X8}", error.Message));
                }
                Save();
            }
            return checks.Skip(2).Any(check => check.Status is not ("Complete" or "Ready")) ? 1 : 0;
        }
        catch (Exception error)
        {
            checks.Add(new Check("Initialization", $"0x{error.HResult:X8}", error.Message));
            Save();
            return 1;
        }
    }

    private static Check ReadAvailability(string name, Func<string> getState)
    {
        try { return new Check(name, getState()); }
        catch (Exception error) { return new Check(name, $"0x{error.HResult:X8}", error.Message); }
    }

    private static async Task<Check> ReadImageAsync(string path)
    {
        var engine = OcrEngine.TryCreateFromUserProfileLanguages()
            ?? throw new InvalidOperationException("Windows OCR has no recognition language matching this user's settings.");
        var image = await StorageFile.GetFileFromPathAsync(Path.GetFullPath(path));
        using var input = await image.OpenReadAsync();
        var decoder = await BitmapDecoder.CreateAsync(input);
        if (decoder.PixelWidth > OcrEngine.MaxImageDimension || decoder.PixelHeight > OcrEngine.MaxImageDimension)
            throw new ArgumentException($"Input exceeds the Windows OCR limit of {OcrEngine.MaxImageDimension} pixels per side.");
        using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied);
        var result = await engine.RecognizeAsync(bitmap);
        return new Check("ocr", "Complete", result.Text);
    }

    private static string Defaults(string operation) => operation switch
    {
        "structured" => "Return the capital of France as a JSON object with a city field.",
        "summarize" or "rewrite" => Sample,
        "table" => "Create a table: France — Paris. Japan — Tokyo.",
        "context" => "The project code is Cedar. Reply with OK.",
        _ => Capital
    };

    private static async Task<T> AwaitResult<T, TProgress>(IAsyncOperationWithProgress<T, TProgress> operation, CancellationToken cancellation, Action? progress = null)
    {
        if (progress != null) operation.Progress = (_, part) => {
            if (part is not null && part is not "") progress();
        };
        using var registration = cancellation.Register(operation.Cancel);
        return await operation;
    }

    private static async Task<T> AwaitResult<T>(IAsyncOperation<T> operation, CancellationToken cancellation, Action? progress = null)
    {
        using var registration = cancellation.Register(operation.Cancel);
        return await operation;
    }

    private static async Task<Check> RunOperation(LanguageModel model, string operation, string prompt, string? schema,
        string? followUp, CancellationToken cancellation, Action progress)
    {
        if (string.IsNullOrWhiteSpace(prompt) || prompt.Length > 12000)
            throw new ArgumentException("Enter a prompt between 1 and 12000 characters.");

        switch (operation)
        {
            case "prompt-length":
                return new Check(operation, "Complete", model.GetUsablePromptLength(prompt).ToString());
            case "generate":
            case "stream":
                if (model.GetUsablePromptLength(prompt) < (ulong)prompt.Length)
                    throw new ArgumentException("The prompt does not fit the model context.");
                int chunks = 0;
                var pending = model.GenerateResponseAsync(prompt);
                pending.Progress = (_, part) => {
                    if (string.IsNullOrEmpty(part)) return;
                    Interlocked.Increment(ref chunks);
                    progress();
                };
                var generated = await AwaitResult(pending, cancellation);
                return new Check(operation, generated.Status.ToString(), generated.Text,
                    operation == "stream" ? chunks : null);
            case "context":
                if (string.IsNullOrWhiteSpace(followUp) || followUp.Length > 12000)
                    throw new ArgumentException("This operation needs a follow-up prompt of at most 12000 characters.");
                using (var context = model.CreateContext())
                {
                    var options = new LanguageModelOptions();
                    var first = await AwaitResult(model.GenerateResponseAsync(context, prompt, options), cancellation, progress);
                    if (first.Status != LanguageModelResponseStatus.Complete)
                        return new Check(operation, first.Status.ToString(), first.Text);
                    var second = await AwaitResult(model.GenerateResponseAsync(context, followUp, options), cancellation, progress);
                    return new Check(operation, second.Status.ToString(), second.Text);
                }
            case "structured":
                if (string.IsNullOrWhiteSpace(schema) || schema.Length > 16000)
                    throw new ArgumentException("This operation needs a JSON schema of at most 16000 characters.");
                using (var definition = JsonDocument.Parse(schema))
                    if (definition.RootElement.ValueKind != JsonValueKind.Object)
                        throw new ArgumentException("The schema must be a JSON object.");
                var structured = await AwaitResult(model.GenerateStructuredJsonResponseAsync(prompt, schema), cancellation, progress);
                return new Check(operation, structured.Status.ToString(), structured.Text);
            case "rewrite":
                var rewrite = await AwaitResult(new TextRewriter(model).RewriteAsync(prompt), cancellation, progress);
                return new Check(operation, rewrite.Status.ToString(), rewrite.Text);
            case "summarize":
                var summary = await AwaitResult(new TextSummarizer(model).SummarizeAsync(prompt), cancellation, progress);
                return new Check(operation, summary.Status.ToString(), summary.Text);
            case "table":
                var table = await AwaitResult(new TextToTableConverter(model).ConvertAsync(prompt), cancellation, progress);
                return new Check(operation, table.Status.ToString(),
                    table.Status == LanguageModelResponseStatus.Complete
                        ? JsonSerializer.Serialize(table.GetRows().Select(row => row.GetColumns())) : null);
            case "embed":
                var embedding = model.GenerateEmbeddingVectors(prompt);
                return new Check(operation, embedding.Status.ToString(),
                    JsonSerializer.Serialize(embedding.EmbeddingVectors));
            default:
                throw new ArgumentException($"Unknown operation: {operation}.");
        }
    }
}
'@
        'src/NuGet.Config' = @'
<configuration><packageSources><clear/><add key="nuget.org" value="https://api.nuget.org/v3/index.json"/></packageSources></configuration>
'@
        'src/packages.lock.json' = @'
{
  "version": 1,
  "dependencies": {
    "net10.0-windows10.0.26100": {
      "Microsoft.WindowsAppSDK.AI": {
        "type": "Direct",
        "requested": "[2.7.2, 2.7.2]",
        "resolved": "2.7.2",
        "contentHash": "PZui6EnJBhntWbU1ycEjW9+nbkKT2Q8fYRD8anpb5T7AV5kahKRZ239sbXKV9dJqGeaLveWkEnUzz1ajh0Jzkw==",
        "dependencies": {
          "Microsoft.WindowsAppSDK.Base": "2.7.2",
          "Microsoft.WindowsAppSDK.Foundation": "2.7.2"
        }
      },
      "Microsoft.Windows.SDK.BuildTools": {
        "type": "Transitive",
        "resolved": "10.0.26100.4654",
        "contentHash": "2mgcOlj/t2RfSyyw+pVESfO+Tk1RkfQzto9Vrq42M1lUQIfQEwbi8QLha9GXWIOj+TFzeHIEJckIoF25mgiM8A=="
      },
      "Microsoft.Windows.SDK.BuildTools.MSIX": {
        "type": "Transitive",
        "resolved": "1.7.251221100",
        "contentHash": "f4aIZJ0NUth2403oxrpR+9rxVzZVI6dabqB21u8ncnk8eJAKCs9m77E4iYAnvP1YwrRe4axz3f8+yUcttNSfEA=="
      },
      "Microsoft.WindowsAppSDK.Base": {
        "type": "Transitive",
        "resolved": "2.7.2",
        "contentHash": "ltXVvJ/8ewrkDuJmv3fxP2xFzFy0vi/nAIC3EWpj3nJq3EBa3hYzGbemoQ+aPeIsThSxKFGZyC41f7Ue4dlwZw==",
        "dependencies": {
          "Microsoft.Windows.SDK.BuildTools": "10.0.26100.4654",
          "Microsoft.Windows.SDK.BuildTools.MSIX": "1.7.251221100"
        }
      },
      "Microsoft.WindowsAppSDK.Foundation": {
        "type": "Transitive",
        "resolved": "2.7.2",
        "contentHash": "z650won19pptiQXR4qlYiCXmiDBMnVxPPEvp0HlOuYRAxZYX9LbjW0F+ZNbGNnNTwwWQIVNgIUj54rgHdDIq9A==",
        "dependencies": {
          "Microsoft.WindowsAppSDK.Base": "[2.7.2, 3.0.0)",
          "Microsoft.WindowsAppSDK.InteractiveExperiences": "[2.7.2, 3.0.0)"
        }
      },
      "Microsoft.WindowsAppSDK.InteractiveExperiences": {
        "type": "Transitive",
        "resolved": "2.7.2",
        "contentHash": "x0S1gMmlseseHdSa3fGii7iBwnaCoDT1hrovdigqs5y4cRFnM/sP9uavQIg2ScNXTigAYWMV7pfoLg/6HpQ5zA==",
        "dependencies": {
          "Microsoft.WindowsAppSDK.Base": "2.7.2"
        }
      }
    },
    "net10.0-windows10.0.26100/win-x64": {
      "Microsoft.WindowsAppSDK.Foundation": {
        "type": "Transitive",
        "resolved": "2.7.2",
        "contentHash": "z650won19pptiQXR4qlYiCXmiDBMnVxPPEvp0HlOuYRAxZYX9LbjW0F+ZNbGNnNTwwWQIVNgIUj54rgHdDIq9A==",
        "dependencies": {
          "Microsoft.WindowsAppSDK.Base": "[2.7.2, 3.0.0)",
          "Microsoft.WindowsAppSDK.InteractiveExperiences": "[2.7.2, 3.0.0)"
        }
      }
    }
  }
}
'@
        'src/PhiRTX.csproj' = @'
<Project Sdk="Microsoft.NET.Sdk">
<PropertyGroup><TargetFramework>net10.0-windows10.0.26100.0</TargetFramework><RestorePackagesWithLockFile>true</RestorePackagesWithLockFile><RestoreLockedMode>true</RestoreLockedMode><UseWPF>true</UseWPF><OutputType>WinExe</OutputType><RuntimeIdentifier>win-x64</RuntimeIdentifier><PlatformTarget>x64</PlatformTarget><WindowsPackageType>MSIX</WindowsPackageType><WindowsAppSDKSelfContained>true</WindowsAppSDKSelfContained><EnableMsixTooling>false</EnableMsixTooling><ImplicitUsings>disable</ImplicitUsings><AssemblyName>PhiRTX</AssemblyName></PropertyGroup>
<ItemGroup><PackageReference Include="Microsoft.WindowsAppSDK.AI" Version="[2.7.2]" /></ItemGroup>
</Project>
'@
        'src/Program.cs' = @'
using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using Microsoft.Windows.AI.Text;

internal sealed class Phi : Window {
    LanguageModel model;
    CancellationTokenSource cancel;
    readonly TextBox question=new(), answer=new();
    readonly TextBlock status=new();
    readonly Button submit=new(),copy=new(),clear=new();
    readonly DispatcherTimer timer=new(){Interval=TimeSpan.FromSeconds(1)};
    readonly System.Diagnostics.Stopwatch elapsed=new();
    string phase="";
    static SolidColorBrush Ink(string rgb)=>new((Color)ColorConverter.ConvertFromString(rgb));
    static void Setup(Button b,string label,bool primary=false){
        b.Content=label; b.Padding=new Thickness(17,9,17,9); b.Cursor=Cursors.Hand;
        b.Foreground=Ink(primary?"#062620":"#F4FAFC"); b.Background=Ink(primary?"#6FE2C5":"#243442");
        b.BorderThickness=new Thickness(0); b.FontSize=14; b.FontWeight=FontWeights.SemiBold;
        b.Margin=new Thickness(6,0,0,0);
        var frame=new FrameworkElementFactory(typeof(Border));
        frame.SetValue(Border.CornerRadiusProperty,new CornerRadius(8));
        frame.SetValue(Border.BackgroundProperty,new TemplateBindingExtension(Button.BackgroundProperty));
        frame.SetValue(Border.PaddingProperty,new TemplateBindingExtension(Button.PaddingProperty));
        var content=new FrameworkElementFactory(typeof(ContentPresenter));
        content.SetValue(HorizontalAlignmentProperty,HorizontalAlignment.Center);
        content.SetValue(VerticalAlignmentProperty,VerticalAlignment.Center);
        frame.AppendChild(content); b.Template=new ControlTemplate(typeof(Button)){VisualTree=frame};
        b.MouseEnter+=(_,_)=>b.Opacity=.78; b.MouseLeave+=(_,_)=>b.Opacity=1;
    }
    static TextBlock Label(string s,int size,string color)=>new(){Text=s,FontSize=size,Foreground=Ink(color),FontWeight=FontWeights.SemiBold,VerticalAlignment=VerticalAlignment.Center};
    public Phi(){
        Title="Phi Silica | Windows AI test"; Width=820; Height=685; MinWidth=550; MinHeight=510;
        WindowStartupLocation=WindowStartupLocation.CenterScreen; Background=Ink("#101923");
        FontFamily=new FontFamily("Segoe UI"); FontSize=15;
        Icon=new System.Windows.Media.Imaging.BitmapImage(new Uri(Path.Combine(AppContext.BaseDirectory,"Silica.png")));
        var grid=new Grid(){Margin=new Thickness(26,20,26,22)};Content=grid;
        foreach(var h in new[]{46,38,115,58,0,36})grid.RowDefinitions.Add(new RowDefinition{Height=h==0?new GridLength(1,GridUnitType.Star):new GridLength(h)});
        void Add(UIElement u,int r){Grid.SetRow(u,r);grid.Children.Add(u);}
        var title=Label("Phi Silica",27,"#F3F8FC");Add(title,0);
        var tag=Label("LOCAL   /   WINDOWS AI",12,"#74DEC8");tag.HorizontalAlignment=HorizontalAlignment.Right;Add(tag,0);
        Add(Label("Your prompt",15,"#DCE5EF"),1);
        void Field(TextBox t,int row){
            t.Background=Ink("#172431");t.Foreground=Ink("#F5F8FA");t.CaretBrush=Ink("#84F7D8");t.BorderThickness=new Thickness(0);
            t.TextWrapping=TextWrapping.Wrap;t.AcceptsReturn=true;t.VerticalScrollBarVisibility=ScrollBarVisibility.Auto;t.FontSize=16;
            Add(new Border{Child=t,Background=t.Background,CornerRadius=new CornerRadius(11),Padding=new Thickness(14,12,10,12),BorderBrush=Ink("#314456"),BorderThickness=new Thickness(1)},row);
        }
        Field(question,2);Field(answer,4);answer.IsReadOnly=true;
        question.ToolTip="Ctrl + Enter to send";answer.ToolTip="The latest answer stays visible until you send another prompt.";
        Setup(submit,"Send  ↗",true);Setup(copy,"Copy");Setup(clear,"Clear");
        var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Center};
        buttons.Children.Add(clear);buttons.Children.Add(copy);buttons.Children.Add(submit);
        Add(Label("Answer",15,"#DCE5EF"),3);Add(buttons,3);
        status.Foreground=Ink("#ACC1D2"); status.FontSize=13;status.VerticalAlignment=VerticalAlignment.Bottom;status.TextTrimming=TextTrimming.CharacterEllipsis; Add(status,5);
        status.Text="Ctrl + Enter to send · Each request starts without history.";
        timer.Tick+=(_,_)=>status.Text=phase+"  ·  "+elapsed.Elapsed.ToString(@"mm\:ss");
        submit.Click+=async(_,_)=>{if(cancel!=null){cancel.Cancel();phase="Cancelling …";}else await Send();};
        clear.Click+=(_,_)=>{question.Clear();answer.Clear();status.Text="Ready";question.Focus();};
        copy.Click+=(_,_)=>{if(answer.Text.Length>0)try{Clipboard.SetText(answer.Text);status.Text="Answer copied";}catch{status.Text="Clipboard unavailable";}};
        question.PreviewKeyDown+=async(_,e)=>{if(e.Key==Key.Enter&&Keyboard.Modifiers==ModifierKeys.Control&&cancel==null){e.Handled=true;await Send();}};
        Loaded+=(_,_)=>question.Focus();
        Closed+=(_,_)=>{cancel?.Cancel();if(cancel==null)model?.Dispose();};
    }
    async Task<string> Ask(string text,CancellationToken ct){
        if(model==null){
            phase="Loading model …";var load=LanguageModel.CreateAsync();
            using var onCancel=ct.Register(()=>load.Cancel());model=await load;
        }
        ct.ThrowIfCancellationRequested();phase="Generating response …";
        var op=model.GenerateResponseAsync(text);
        using var stop=ct.Register(()=>op.Cancel());
        var result=await op;
        if(result.Status!=LanguageModelResponseStatus.Complete) throw new Exception(result.Status+" "+result.ExtendedError?.Message);
        return result.Text;
    }
    async Task Send(){
        string text=question.Text.Trim();if(text.Length==0){question.Focus();status.Text="Enter a prompt first.";return;}
        cancel=new(); var ct=cancel.Token;
        clear.IsEnabled=copy.IsEnabled=false;submit.Content="Cancel";question.IsReadOnly=true;
        answer.Clear();phase="Starting …";status.Text="The first response may take several minutes.";
        elapsed.Restart();timer.Start();
        try{answer.Text=await Task.Run(()=>Ask(text,ct));status.Text=$"Completed in {elapsed.Elapsed.TotalSeconds:F0} s  ·  No history saved";answer.ScrollToHome();}
        catch(Exception ex){status.Text=ct.IsCancellationRequested?"Cancelled":"Local inference failed";if(!ct.IsCancellationRequested)answer.Text=$"{ex.Message} (0x{ex.HResult:X8})";model?.Dispose();model=null;}
        finally{timer.Stop();elapsed.Stop();submit.Content="Send  ↗";cancel.Dispose();cancel=null;question.IsReadOnly=false;clear.IsEnabled=copy.IsEnabled=true;}
    }
    [STAThread] public static void Main(string[] args){
        if(args.Length==3 && args[0]=="--model-request"){
            Environment.ExitCode=Task.Run(()=>NativeModelRequest.RunAsync(args[1],args[2])).GetAwaiter().GetResult();
            return;
        }
        var app=new Application();
        app.Run(new Phi());
    }
}
'@
        'src/Silica.png' = @'
iVBORw0KGgoAAAANSUhEUgAAAJYAAACWCAIAAACzY+a1AAABqElEQVR4nO3UsU0DQRRFUZdACLFzIhqgIRBF0giVkJJj+fnuHukWME/nay5PL1elu8xfoH+GMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzbQjfP7+OGsJ8CPMhzHcWQt0whPnuQbj9Z+7fnfcizO9FmN+LML8XYX7voxB+/HznQogQ4TqECBGuQ4gQ4TqECM9B+Pz6Ng8hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hQoTrECJEuA4hwnMTPnIIESJchxAhwnUIESJchxDhsQiPFMJ8CPMhzIcwH8J8ByTUAQn/3unBQpgPYT6E+c5CqBuGMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIcyHMB/CfAjzIbzW+wXC7SVW4tYRzgAAAABJRU5ErkJggg==
'@
        'tools/Aion-WebGPU.json' = @'
{
  "base": "https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B-ONNX-WebGPU/resolve/1677687f0a7ff7d635dbaf2d00e82f5fa5d42c7b",
  "files": [
    {
      "name": "LICENSE",
      "length": 1074,
      "sha256": "7DF20DCDF9197E9945C14858D41C60F11B52B93E5B69E2B63416B874D598D322"
    },
    {
      "name": "config.json",
      "length": 1781,
      "sha256": "7BCA3022656FDEE3C69E720588A3C5F1DED623E432F5408F14541BDEFB393435"
    },
    {
      "name": "generation_config.json",
      "length": 252,
      "sha256": "9FFE7B71A299E181B03005A9143DAFEA3A374EF76365A18AD2C05FC229BE263D"
    },
    {
      "name": "genai_config.json",
      "length": 1571,
      "sha256": "3C01587E82BC921D0965EAA77CCAB3CB1A440B9629C7AA65BEDCB3C302922C9F"
    },
    {
      "name": "chat_template.jinja",
      "length": 4286,
      "sha256": "36F20C222F9F7CC374987623008542E7C4D63D3B9C35FD6B05518A04AF35DF03"
    },
    {
      "name": "tokenizer_config.json",
      "length": 342,
      "sha256": "58CEC46A03FA520F03C961A0282C86A97492190170565D88A9213D5C7768A554"
    },
    {
      "name": "tokenizer.json",
      "length": 15524476,
      "sha256": "7EA8BDF68C3E7549A3FB4342523288CE628F6AB56A618F9A4DFB234A0B4D46A8"
    },
    {
      "name": "model.onnx",
      "length": 1092291,
      "sha256": "3A3F5C67C1BCC70D3C81AB2350D7D3AD09419CE925F0DED96A3731725EDCDB19"
    },
    {
      "name": "model.onnx.data",
      "length": 1291678720,
      "sha256": "685D5D028F951401CDBC427D613ABF284232B89ED22187FAA9CAA12AC289B7C9"
    }
  ]
}
'@
        'tools/AionSmoke/AionSmoke.csproj' = @'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0-windows10.0.26100.0</TargetFramework>
    <RuntimeIdentifier>win-x64</RuntimeIdentifier>
    <PlatformTarget>x64</PlatformTarget>
    <ImplicitUsings>enable</ImplicitUsings>
    <Nullable>enable</Nullable>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="AionInstructPreview.Text.Framework" Version="[1.1.1]" />
    <PackageReference Include="Microsoft.Windows.CsWinRT" Version="[2.3.1]" />
    <PackageReference Include="Microsoft.WindowsAppSDK.Foundation" Version="[2.0.20]" />
  </ItemGroup>
</Project>
'@
        'tools/AionSmoke/NuGet.Config' = @'
<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="verified-aion" value="../../../package-cache" />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
  </packageSources>
  <packageSourceMapping>
    <packageSource key="verified-aion"><package pattern="AionInstructPreview.*" /></packageSource>
    <packageSource key="nuget.org"><package pattern="*" /></packageSource>
  </packageSourceMapping>
</configuration>
'@
        'tools/AionSmoke/Program.cs' = @'
using System.Runtime.InteropServices;
using System.Text.Json;
using AionInstructPreview.Text;

if (args.Length is < 1 or > 2)
{
    Console.Error.WriteLine("Usage: AionSmoke <result.json> [input.txt]");
    return 2;
}

string prompt = args.Length == 2 ? File.ReadAllText(args[1]) : "What is the capital of France? Reply with one word.";
try
{
    Packages.Attach("Microsoft.WindowsAppRuntime.2_8wekyb3d8bbwe", (2UL << 48) | (1UL << 16));
    Packages.Attach("Microsoft.AionInstructPreview.Framework.1.0_8wekyb3d8bbwe", (1UL << 48) | (1UL << 32) | 2UL);
    using var model = await LanguageModel.CreateAsync();
    using var context = model.CreateContext();
    var options = new LanguageModelOptions { Temperature = 0.5f, TopP = 0.9f, TopK = 40 };
    var response = await model.GenerateResponseAsync(context, prompt, options);
    bool passed = response.Status == LanguageModelResponseStatus.Complete && !string.IsNullOrWhiteSpace(response.Text);
    File.WriteAllText(args[0], JsonSerializer.Serialize(new
    {
        passed,
        status = response.Status.ToString(),
        answer = response.Text
    }));
    return passed ? 0 : 1;
}
catch (Exception error)
{
    File.WriteAllText(args[0], JsonSerializer.Serialize(new
    {
        passed = false,
        status = $"{error.GetType().Name} 0x{error.HResult:X8}",
        detail = error.Message
    }));
    return 1;
}

internal static class Packages
{
    [DllImport("kernelbase.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int TryCreatePackageDependency(
        IntPtr user, string family, ulong version, int architectures, int lifetime,
        string? artifact, int options, out IntPtr dependency);

    [DllImport("kernelbase.dll", ExactSpelling = true)]
    private static extern int AddPackageDependency(
        IntPtr dependency, int rank, int options, out IntPtr context, out IntPtr resolvedName);

    public static void Attach(string family, ulong version)
    {
        int result = TryCreatePackageDependency(IntPtr.Zero, family, version, 4, 0, null, 0, out var id);
        if (result == 0)
        {
            result = AddPackageDependency(id, 0, 0, out _, out _);
        }
        if (result != 0)
        {
            throw new COMException($"Could not attach the framework package {family}.", result);
        }
    }
}
'@
        'tools/AionWebGpu.py' = @'
"""Smoke-test Microsoft's Aion ONNX WebGPU model."""

import json
import sys
from pathlib import Path

import onnxruntime_genai as genai


def run(directory: Path, text: str | None = None) -> dict:
    config = genai.Config(str(directory))
    config.clear_providers()
    config.append_provider("webgpu")
    model = genai.Model(config)
    tokenizer = genai.Tokenizer(model)
    messages = [{"role": "user", "content": text or "What is the capital of France? Reply with one word."}]
    template = (directory / "chat_template.jinja").read_text(encoding="utf-8")
    prompt = tokenizer.apply_chat_template(
        json.dumps(messages), template_str=template, add_generation_prompt=True
    )
    tokens = tokenizer.encode(prompt)
    params = genai.GeneratorParams(model)
    if len(tokens) >= 4096:
        raise ValueError("The prompt exceeds the configured context window.")
    params.set_search_options(max_length=min(4096, len(tokens) + (128 if text else 64)), do_sample=False)
    generator = genai.Generator(model, params)
    generator.append_tokens(tokens)
    stream = tokenizer.create_stream()
    parts = []
    while not generator.is_done():
        generator.generate_next_token()
        parts.append(stream.decode(generator.get_next_tokens()[0]))
    answer = "".join(parts).strip()
    return {"passed": bool(answer) if text else "paris" in answer.lower(), "answer": answer, "backend": "WebGPU"}


if __name__ == "__main__":
    result_path = Path(sys.argv[2])
    try:
        prompt = Path(sys.argv[3]).read_text(encoding="utf-8") if len(sys.argv) == 4 else None
        result = run(Path(sys.argv[1]), prompt)
    except Exception as error:
        result = {"passed": False, "detail": f"{type(error).__name__}: {error}"}
    result_path.write_text(json.dumps(result), encoding="utf-8")
    sys.exit(0 if result["passed"] else 1)
'@
        'tools/aion-webgpu-requirements.txt' = @'
numpy==2.5.5 --hash=sha256:20145b11776d2f7570cd61351b156a51d3a341822282095baa819d87272bc710
onnxruntime-webgpu==1.27.0 --hash=sha256:e60e9f37d419d5276268b01cb6dcf1cd7e8e31f2399258749fef996871e0972e
flatbuffers==26.12.11 --hash=sha256:d66fbef33012bcb895eed8254f91ced8c3d5ef4ed6019ae3fe96195edd53e6b3
packaging==26.4 --hash=sha256:81383611a09c1bc0b08b76e0fd5829d7c6824c65b27a6aee339da133f4233ea2
protobuf==7.37.1 --hash=sha256:95e9203bdda228df098d4edee78602d00d31939189cddebd488e2c3990834cc8
'@
        'tools/aion-genai-requirements.txt' = @'
onnxruntime-genai==0.14.1 --hash=sha256:d63c8cf7e5734dfe627c2c036c76a149509a95bfca799317fc501c84d2a8191c
'@
        'tools/media-requirements.txt' = @'
comtypes==1.5.1 --hash=sha256:364728c248bab2e5306739b008cebd203fc4d8293c5e3fc70d418e72a6c51be7
windowsml[with-ort]==2.9.42a0 --hash=sha256:8b3b072ed81a9b0d5ba2e462dc8f8ed8dfb41b9a656c6fdcfc085b17218a44cf
onnxruntime-windowsml==1.30.1.202610302006 --hash=sha256:a5777d63a36e2961438993c1928830dd9906d1f6d12e18e1ecd37a3a95a1e063
numpy==2.5.5 --hash=sha256:20145b11776d2f7570cd61351b156a51d3a341822282095baa819d87272bc710
pillow==13.0.0 --hash=sha256:f7cbb7a64e7ec664775195e4f81923bc8a93d9451b963f844e59118f63147a7a
onnx==1.23.2 --hash=sha256:9b382ba898a7c142a0801d03cf04ecabced96c1543c7b643a86f0928143802de
ml_dtypes==0.7.0 --hash=sha256:306a494aee4ec6e1fc88cd9d5ce8b84973edb0f05b884fcf3883cf3d79700ba5
typing_extensions==4.16.0 --hash=sha256:481caa481374e813c1b176ada14e97f1f67a4539ce9cfeb3f350d78d6370c2e8
flatbuffers==26.12.11 --hash=sha256:d66fbef33012bcb895eed8254f91ced8c3d5ef4ed6019ae3fe96195edd53e6b3
packaging==26.4 --hash=sha256:81383611a09c1bc0b08b76e0fd5829d7c6824c65b27a6aee339da133f4233ea2
protobuf==7.37.1 --hash=sha256:95e9203bdda228df098d4edee78602d00d31939189cddebd488e2c3990834cc8
'@
        'tools/Install-Aion.ps1' = @'
function Get-AionAsset {
    param([string]$Name, [string]$Sha256, [long]$Length)
    if ($Name -notmatch '^AionInstructPreview\.[A-Za-z0-9._-]+$') { throw 'Unexpected Aion release asset name.' }
    $file = Join-Path $cache $Name
    if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -eq $Length -and
        (Get-FileHash -LiteralPath $file).Hash -eq $Sha256) { return $file }
    $part = "$file.partial"
    try {
        $options = @('--fail','--location','--proto','=https','--proto-redir','=https','--connect-timeout','25','--progress-bar','--max-filesize',"$Length",'--output',$part,"$aionRelease/$Name")
        Invoke-LocalProcess (Get-Command "$env:SystemRoot/System32/curl.exe").Source $options -Timeout 1800
        if ((Get-Item -LiteralPath $part).Length -ne $Length -or
            (Get-FileHash -LiteralPath $part).Hash -ne $Sha256) {
            throw "Release asset SHA-256 or size mismatch: $Name"
        }
        Move-Item -LiteralPath $part -Destination $file -Force
        return $file
    } finally {
        if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force }
    }
}

function Install-AionFramework {
    if (!$script:acceptedPreview) { throw 'The preview terms must be accepted first.' }
    $packageName = 'AionInstructPreview.LanguageModel.Framework_1.1.0.2_x64.msix'
    $manifestFile = Get-AionAsset "$packageName.parts.json" '9EB2767D4F4C39513D625305300293309C1595B1FFD79C377DFA079ED8B6DDE8' 1156
    $manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
    if ($manifest.fileName -cne $packageName -or $manifest.schemaVersion -ne 1) {
        throw 'Unexpected Aion split package manifest.'
    }
    $msix = Join-Path $cache $packageName
    if (!(Test-Path -LiteralPath $msix) -or (Get-FileHash -LiteralPath $msix).Hash -ne $manifest.sha256) {
        if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($cache)).AvailableFreeSpace -lt 7GB -or
            [IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:ProgramFiles)).AvailableFreeSpace -lt 4GB) {
            throw 'Aion requires free space for download, reassembly, and installation.'
        }
        $pending = "$msix.partial"
        try {
            $output = [IO.File]::Open($pending,[IO.FileMode]::Create)
            try {
                foreach ($part in $manifest.parts) {
                    Show-Status 'DOWNLOAD' $part.name Cyan
                    $file = Get-AionAsset $part.name $part.sha256 $part.length
                    $stream = [IO.File]::OpenRead($file)
                    try { $stream.CopyTo($output) } finally { $stream.Dispose() }
                    Remove-Item -LiteralPath $file -Force
                }
            } finally { $output.Dispose() }
            if ((Get-Item -LiteralPath $pending).Length -ne $manifest.length -or
                (Get-FileHash -LiteralPath $pending).Hash -ne $manifest.sha256) {
                throw 'The assembled Aion framework failed verification.'
            }
            Move-Item -LiteralPath $pending -Destination $msix -Force
        } finally {
            if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Force }
        }
    }
    $signature = Get-AuthenticodeSignature -FilePath $msix
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '^CN=Microsoft Corporation,') {
        throw 'The Aion MSIX did not pass Microsoft signature verification.'
    }
    try { Add-AppxPackage -Path $msix -ErrorAction Stop }
    catch {
        if ($_.Exception.Message -match '0x80070005') { throw 'Aion registration denied (0x80070005). Retry from the signed-in Windows desktop and check app deployment policy.' }
        throw
    }
}

function Invoke-Aion {
    param([int]$Attempt)
    Assert-DirectGpu
    $runtime = Get-AppxPackage -Name 'Microsoft.WindowsAppRuntime.2' |
        Where-Object { $_.Architecture -eq 'X64' -and $_.Status -eq 'Ok' -and $_.Version -ge [version]'2.0.1.0' }
    if (!$runtime) { Install-WingetPackage 'Microsoft.WindowsAppRuntime.2' }
    $framework = Get-AppxPackage -Name 'Microsoft.AionInstructPreview.Framework.1.0' |
        Where-Object { $_.Architecture -eq 'X64' -and $_.Status -eq 'Ok' -and $_.Version -ge [version]'1.1.0.2' }
    if (!$framework) {
        Install-AionFramework
        $framework = Get-AppxPackage -Name 'Microsoft.AionInstructPreview.Framework.1.0' |
            Where-Object { $_.Architecture -eq 'X64' -and $_.Status -eq 'Ok' -and $_.Version -ge [version]'1.1.0.2' }
        if (!$framework) { throw 'Aion installation completed without a usable framework registration.' }
    }
    Show-Status 'INSTALLED' "Aion framework $($framework.Version). Checking the execution provider." DarkCyan
    $null = Get-AionAsset 'AionInstructPreview.Text.Framework.1.1.1.nupkg' '057A96339B76742B050E20F0A1FB796FB4323942D81613B4D580756E5BAAFCDE' 55877
    $paths = @("$env:ProgramFiles/dotnet/dotnet.exe",'dotnet.exe')
    $dotnet = Find-Executable $paths
    if (!$dotnet -or !(@(& $dotnet --list-sdks) -match '^10\.')) {
        Install-WingetPackage 'Microsoft.DotNet.SDK.10'
        $dotnet = Find-Executable $paths
        if (!$dotnet -or !(@(& $dotnet --list-sdks) -match '^10\.')) { throw '.NET 10 SDK was not detected.' }
    }
    $project = Join-Path $PSScriptRoot 'AionSmoke/AionSmoke.csproj'
    $exe = Join-Path $PSScriptRoot 'AionSmoke/bin/Release/net10.0-windows10.0.26100.0/win-x64/AionSmoke.exe'
    if ($Attempt -le 2 -or !(Test-Path -LiteralPath $exe)) {
        $nugetConfig = Join-Path $PSScriptRoot 'AionSmoke/NuGet.Config'
        $resolved=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'AionSmoke/../../../package-cache'))
        if ($resolved.TrimEnd([char]92) -ne [IO.Path]::GetFullPath($cache).TrimEnd([char]92)) { throw 'Unexpected Aion SDK cache directory.' }
        Invoke-LocalProcess $dotnet @('restore',$project,'--configfile',$nugetConfig) -Timeout 300
        $buildArgs = @('build',$project,'-c','Release','--nologo','--no-restore')
        if ($Attempt -eq 2) { $buildArgs += '--no-incremental' }
        Invoke-LocalProcess $dotnet $buildArgs -Timeout 300
    }
    $resultPath = Join-Path $cache 'aion-selftest.json'
    if (Test-Path -LiteralPath $resultPath) { Remove-Item -LiteralPath $resultPath -Force }
    $failure = $null
    try { Invoke-LocalProcess $exe @($resultPath) -Timeout 240 }
    catch { $failure = $_ }
    if (!(Test-Path -LiteralPath $resultPath)) {
        if ($failure) { throw $failure }
        throw 'Aion Preview exited without test results.'
    }
    $result = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
    if (!$result.passed) {
        if ($result.detail -match 'EngineErrorEpDeviceUnavailable') {
            throw "Aion inference: $($result.status). The Microsoft framework is registered but it has no compatible execution provider on this device (EngineErrorEpDeviceUnavailable)."
        }
        throw "Aion inference: $($result.status) $($result.detail)"
    }
    if ($result.answer -notmatch '\bParis\b') { Write-Warning 'Aion generated text but missed the reference answer (Paris). Generation and answer quality are reported separately.' }
    $client = Join-Path $cache 'native-client'
    [void][IO.Directory]::CreateDirectory($client)
    Copy-Item -Path (Join-Path (Split-Path -Parent $exe) '*') -Destination $client -Recurse -Force
    return $result.answer.Trim()
}

function Invoke-AionWebGpu {
    Assert-DirectGpu
    Show-Status 'FALLBACK' 'Trying Microsoft Aion ONNX with WebGPU.' Yellow
    $webRoot = Join-Path $cache 'aion-webgpu'
    $modelPath = Join-Path $webRoot 'model'
    $venv = Join-Path $webRoot 'venv314'
    New-Item -ItemType Directory -Path $modelPath -Force | Out-Null
    $python = Join-Path $venv 'Scripts/python.exe'
    $existingEnvironment=Test-Path -LiteralPath $venv
    if ($existingEnvironment -and !(Test-Path -LiteralPath $python)) {throw 'Incomplete environment. Choose a clean environment directory.'}
    if (!(Test-Path -LiteralPath $python)) {
        $launcher = Get-Command py.exe -ErrorAction SilentlyContinue
        if ($launcher) {
            & $launcher.Source -3.14 -I -c 'import sys;sys.exit(sys.version_info[:3]!=(3,14,11) or sys.maxsize<=2**32 or not sys._is_gil_enabled())' 2>$null
            $available = $LASTEXITCODE -eq 0
        } else { $available = $false }
        if (!$available) { Install-WingetPackage 'Python.Python.3.14' }
        $launcherPath = Find-Executable @('py.exe',"$env:LOCALAPPDATA/Programs/Python/Launcher/py.exe","$env:SystemRoot/py.exe")
        if (!$launcherPath) { throw 'Python 3.14 launcher was not found.' }
        Invoke-LocalProcess $launcherPath @('-3.14','-m','venv',$venv)
    }
    & $python -I -c 'import sys;sys.exit(sys.version_info[:3]!=(3,14,11) or sys.maxsize<=2**32 or not sys._is_gil_enabled())'
    if ($LASTEXITCODE -ne 0) {throw 'Expected the CPython 3.14.11 x64 GIL environment.'}
    # pip 24.2+ uses the Windows certificate store by default on Python 3.14.
    $trustArgs=@()
    $pipVersion=& $python -c 'from importlib.metadata import version; print(version("pip"))'
    if ($LASTEXITCODE -ne 0) {throw 'Unable to check pip in the WebGPU environment.'}
    if ([version]($pipVersion -replace '^(\d+\.\d+).*','$1') -lt [version]'24.2') {
        $trustArgs=@('--use-feature=truststore')
    }
    $required = 'from importlib.metadata import version; assert version("numpy") == "2.5.5"; assert version("onnxruntime-webgpu") == "1.27.0"; assert version("onnxruntime-genai") == "0.14.1"'
    & $python -c $required 2>$null
    if ($LASTEXITCODE -ne 0) {
        if ($existingEnvironment) {throw 'Existing WebGPU environment differs from the pinned requirements.'}
        Invoke-LocalProcess $python (@('-I','-m','pip','install')+$trustArgs+@('--only-binary=:all:','--disable-pip-version-check','--index-url','https://pypi.org/simple','--require-hashes','--requirement',"$PSScriptRoot/aion-webgpu-requirements.txt")) -Timeout 600
        if ($existingEnvironment) {throw 'Existing WebGPU environment differs from the pinned requirements.'}
        Invoke-LocalProcess $python (@('-I','-m','pip','install')+$trustArgs+@('--only-binary=:all:','--disable-pip-version-check','--index-url','https://pypi.org/simple','--require-hashes','--no-deps','--requirement',"$PSScriptRoot/aion-genai-requirements.txt")) -Timeout 300
    }
    $catalog = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Aion-WebGPU.json') -Raw | ConvertFrom-Json
    foreach ($asset in $catalog.files) {
        if ($asset.name -notmatch '^[a-zA-Z0-9_.-]+$') { throw 'Unexpected Aion WebGPU asset name.' }
        $file = Join-Path $modelPath $asset.name
        if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -eq $asset.length -and
            (Get-FileHash -LiteralPath $file).Hash -eq $asset.sha256) { continue }
        if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($modelPath)).AvailableFreeSpace -lt ($asset.length + 1GB)) {
            throw 'Not enough free space for the Aion WebGPU model.'
        }
        Show-Status 'DOWNLOAD' $asset.name Cyan
        $pending = "$file.partial"
        try {
            $curl = (Get-Command "$env:SystemRoot/System32/curl.exe").Source
            Invoke-LocalProcess $curl @('--fail','--location','--proto','=https','--proto-redir','=https','--connect-timeout','25','--progress-bar','--output',$pending,'--max-filesize',"$($asset.length)","$($catalog.base)/$($asset.name)") -Timeout 1800
            if ((Get-Item -LiteralPath $pending).Length -ne $asset.length -or
                (Get-FileHash -LiteralPath $pending).Hash -ne $asset.sha256) {
                throw "The Aion WebGPU asset failed verification: $($asset.name)"
            }
            Move-Item -LiteralPath $pending -Destination $file -Force
        } finally {
            if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Force }
        }
    }
    $resultPath = Join-Path $webRoot 'result.json'
    if (Test-Path -LiteralPath $resultPath) { Remove-Item -LiteralPath $resultPath -Force }
    try { Invoke-LocalProcess $python @((Join-Path $PSScriptRoot 'AionWebGpu.py'),$modelPath,$resultPath) -Timeout 240 }
    catch {
        if (!(Test-Path -LiteralPath $resultPath)) { throw }
    }
    $result = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
    if (!$result.passed -or [string]::IsNullOrWhiteSpace($result.answer)) { throw "Aion WebGPU test failed. $($result.detail) $($result.answer)" }
    return "WebGPU: $($result.answer)"
}
'@
        'tools/Install-Media.ps1' = @'
function Get-MediaRoot { return Join-Path $cache 'media' }

function Find-MediaDecoder {
    $ff = Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ff) { return $ff.Source }
    foreach ($path in @("$env:LOCALAPPDATA/Microsoft/WinGet/Links/ffmpeg.exe","$env:ProgramFiles/WinGet/Links/ffmpeg.exe")){
        if (Test-Path -LiteralPath $path) { return $path }
    }
    foreach ($base in @("$env:LOCALAPPDATA/Microsoft/WinGet/Packages","$env:ProgramFiles/WinGet/Packages")) {
        $file = Get-ChildItem -Path "$base/Gyan.FFmpeg.Shared_*/ffmpeg-*/bin/ffmpeg.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($file) { return $file.FullName }
    }
}

function Install-Media {
    $folder = Get-MediaRoot
    $venv = Join-Path $folder 'env314'
    $exe = Join-Path $venv 'Scripts/python.exe'
    $catalog = Get-Content -Raw -LiteralPath "$PSScriptRoot/media/models.json" | ConvertFrom-Json
    $items = @($catalog | Where-Object {
        if (!$_.url) { return $false }
        $dest = Join-Path $folder $_.file
        !(Test-Path -LiteralPath $dest) -or (Get-Item -LiteralPath $dest).Length -ne $_.size -or (Get-FileHash -LiteralPath $dest).Hash -ne $_.sha256
    })
    $required = [long](($items | Measure-Object size -Sum).Sum)
    $existingEnvironment=Test-Path -LiteralPath $venv
    if ($existingEnvironment -and !(Test-Path -LiteralPath $exe)) {throw 'Incomplete environment. Choose a clean environment directory.'}
    if (!(Test-Path -LiteralPath $exe)) { $required += 2GB }
    if ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($folder)).AvailableFreeSpace -lt ($required + 512MB)) {
        throw 'Insufficient free space for the media environment and model cache.'
    }
    New-Item -ItemType Directory -Path "$folder/whisper-tiny" -Force | Out-Null
    if (!(Test-Path -LiteralPath $exe)) {
        $python = Find-Executable @("$env:LOCALAPPDATA/Programs/Python/Python314/python.exe","$env:ProgramFiles/Python314/python.exe")
        if (!$python) {
            $launcher = Find-Executable @('py.exe',"$env:LOCALAPPDATA/Programs/Python/Launcher/py.exe","$env:SystemRoot/py.exe")
            if ($launcher) { $python = & $launcher -3.14 -c 'import sys;print(sys.executable)' 2>$null }
        }
        if (!$python) {
            Install-WingetPackage 'Python.Python.3.14'
            $python = Find-Executable @("$env:LOCALAPPDATA/Programs/Python/Python314/python.exe","$env:ProgramFiles/Python314/python.exe")
        }
        if (!$python) { throw 'Python 3.14 x64 is unavailable.' }
        Invoke-LocalProcess $python @('-I','-m','venv',$venv)
    }
    & $exe -I -c 'import sys;sys.exit(sys.version_info[:3]!=(3,14,11) or sys.maxsize<=2**32 or not sys._is_gil_enabled())'
    if ($LASTEXITCODE -ne 0) {throw 'Expected the CPython 3.14.11 x64 GIL environment.'}
    $check = 'import importlib.metadata as m,sys;sys.exit(any(m.version(k)!=v for k,v in [("windowsml","2.9.42a0"),("onnxruntime-windowsml","1.30.1.202610302006"),("numpy","2.5.5"),("pillow","13.0.0"),("onnx","1.23.2")]))'
    & $exe -I -c $check 2>$null
    if ($LASTEXITCODE) {
        if ($existingEnvironment) {throw 'Existing media environment differs from the pinned requirements.'}
        Invoke-LocalProcess $exe @('-I','-m','pip','install','--disable-pip-version-check','--only-binary=:all:','--index-url','https://pypi.org/simple','--require-hashes','--requirement',"$PSScriptRoot/media-requirements.txt") -Timeout 900
    }
    if (!(Find-MediaDecoder)) { Install-WingetPackage 'Gyan.FFmpeg.Shared' }
    if (!(Find-MediaDecoder)) { throw 'FFmpeg was not found after setup.' }
    foreach ($item in $items) {
        $dest = Join-Path $folder $item.file
        $part = "$dest.$([guid]::NewGuid().ToString('N')).partial"
        Show-Status 'DOWNLOAD' $item.file Cyan
        try {
            Invoke-LocalProcess "$env:SystemRoot/System32/curl.exe" @('--fail','--location','--proto','=https','--proto-redir','=https','--retry','2','--connect-timeout','20','--max-filesize',"$($item.size)",'--output',$part,$item.url) -Timeout 900
            if ((Get-Item -LiteralPath $part).Length -ne $item.size -or (Get-FileHash -LiteralPath $part).Hash -ne $item.sha256) {
                throw "Unexpected size or SHA-256 for $($item.file)."
            }
            [IO.File]::Move($part,$dest,$true)
        } finally { if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part } }
    }
    Invoke-LocalProcess $exe @('-P','-s','-B','-X','utf8',"$PSScriptRoot/media/run.py",$folder,'verify') -Timeout 480
    return 'Whisper Tiny, U2NetP, SESR and LaMa verified. Choose Media from the menu.'
}
'@
        'tools/media/devices.py' = @'
import ctypes as c
from uuid import UUID
from ctypes import wintypes as w
def list_devices():
    p=c.c_void_p
    class Desc(c.Structure):
        _fields_=[("name",w.WCHAR*128),("vendor",w.UINT),("device",w.UINT),("subsystem",w.UINT),("rev",w.UINT),("dedicated",c.c_size_t),("system",c.c_size_t),("shared",c.c_size_t),("luid",c.c_uint64),("flags",w.UINT)]
    def method(obj,slot,*types):
        addr=c.cast(obj,c.POINTER(c.POINTER(p)))[0][slot]
        return c.WINFUNCTYPE(c.c_long,p,*types)(addr)
    factory=p()
    c.OleDLL('dxgi').CreateDXGIFactory1(UUID('770aae78-f26f-4dba-a829-253c83d1b387').bytes_le,c.byref(factory))
    try:
        for i in range(16):
            adapter=p()
            if method(factory,12,w.UINT,c.POINTER(p))(factory,i,c.byref(adapter))!=0: break
            desc=Desc()
            try:
                if method(adapter,10,c.POINTER(Desc))(adapter,c.byref(desc))==0:
                    yield i,desc.name, f'luid_0x{desc.luid>>32:08X}_0x{desc.luid&0xffffffff:08X}'
            finally:method(adapter,2)(adapter)
    finally:method(factory,2)(factory)
if __name__=='__main__':print(list(list_devices()))
'@
        'tools/media/models.json' = @'
[
  {
    "file": "source.onnx",
    "url": "https://huggingface.co/amd/ryzenai-sesr/resolve/bad8fad865bfb9cc88f72818c7079c6667de4d51/sesr_nchw_fp32.onnx",
    "sha256": "4b686864a8b17cf9aaad0d787f7b7a133c95317f408cac5204701d7291199711",
    "size": 93732
  },
  {
    "file": "sesr.onnx",
    "url": "",
    "sha256": "3b5390802e9ee29f569f017866ad2adedbe7f8ef7a2efeed02d6cff1b49cc98b",
    "size": 93674
  },
  {
    "file": "u2netp.onnx",
    "url": "https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2netp.onnx",
    "sha256": "309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8",
    "size": 4574861
  },
  {
    "file": "lama.onnx",
    "url": "https://huggingface.co/gumka/lama-onnx/resolve/d979e5c755d09d8b146fc977c78ec3ea9cdc72ed/lama_fp32.onnx",
    "sha256": "1faef5301d78db7dda502fe59966957ec4b79dd64e16f03ed96913c7a4eb68d6",
    "size": 208044816
  },
  {
    "file": "whisper-tiny/config.json",
    "url": "https://huggingface.co/openai/whisper-tiny/resolve/169d4a4341b33bc18d8881c4b69c2e104e1cc0af/config.json",
    "sha256": "ffdccec4f3211f4c63310f2b7098f309fe70f3952cedc5e4d11e43f5b2379b98",
    "size": 1983
  },
  {
    "file": "whisper-tiny/generation_config.json",
    "url": "https://huggingface.co/openai/whisper-tiny/resolve/169d4a4341b33bc18d8881c4b69c2e104e1cc0af/generation_config.json",
    "sha256": "a5d5325911f16e74001a72fa13d6e208eee51548f994646de1f4b4cc8b35b512",
    "size": 3747
  },
  {
    "file": "whisper-tiny/model.safetensors",
    "url": "https://huggingface.co/openai/whisper-tiny/resolve/169d4a4341b33bc18d8881c4b69c2e104e1cc0af/model.safetensors",
    "sha256": "7ebd0e69e78190ffe1438491fa05cc1f5c1aa3a4c4db3bc1723adbb551ea2395",
    "size": 151061672
  },
  {
    "file": "whisper-tiny/preprocessor_config.json",
    "url": "https://huggingface.co/openai/whisper-tiny/resolve/169d4a4341b33bc18d8881c4b69c2e104e1cc0af/preprocessor_config.json",
    "sha256": "9b5cd03a36fbb8a627c64d98a5b5b126ead95a77720723944487311f0110b666",
    "size": 184990
  },
  {
    "file": "whisper-tiny/tokenizer_config.json",
    "url": "https://huggingface.co/openai/whisper-tiny/resolve/169d4a4341b33bc18d8881c4b69c2e104e1cc0af/tokenizer_config.json",
    "sha256": "2a4c4281cf9f51ac6ccc406fdc711a087afe6530f671fa7b80953edc498275ce",
    "size": 282683
  },
  {
    "file": "whisper-tiny/tokenizer.json",
    "url": "https://huggingface.co/openai/whisper-tiny/resolve/169d4a4341b33bc18d8881c4b69c2e104e1cc0af/tokenizer.json",
    "sha256": "27fc476bfe7f17299480be2273fc0608e4d5a99aba2ab5dec5374b4482d1a566",
    "size": 2480466
  }
]
'@
        'tools/media/run.py' = @'
"""Isolated entry point for local Windows ML workloads."""
import hashlib
import json
import os
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
MODELS = json.loads((HERE / "models.json").read_text(encoding="utf-8-sig"))


def verify(root, name):
    record = next(m for m in MODELS if m["file"] == name)
    path = root / name
    if path.stat().st_size == record["size"]:
        with path.open("rb") as f:
            if hashlib.file_digest(f, "sha256").hexdigest() == record["sha256"]:
                return path
    raise ValueError(f"Bad model checksum for {name}")


def prepare(root):
    import onnx
    if not (root / "sesr.onnx").exists():
        model = onnx.load(verify(root, "source.onnx"))
        # Fold the identity alias for the shared mean weights before DirectML import.
        node = model.graph.node[0]
        assert node.op_type == "Identity"
        src, dst = node.input[0], node.output[0]
        del model.graph.node[0]
        for n in model.graph.node:
            for i, x in enumerate(n.input):
                if x == dst:
                    n.input[i] = src
        with (root / "sesr.onnx").open("xb") as stream:
            stream.write(model.SerializeToString())
    for entry in MODELS:
        verify(root, entry["file"])
    import speech, vision
    if "DmlExecutionProvider" not in vision.ort.get_available_providers():
        raise RuntimeError("DirectML is unavailable")
    print("Verified speech and image models. DirectML provider available.")


def main(root, action, *args):
    root = Path(root).resolve(strict=True)
    os.environ["LOCAL_AI_MODELS"] = str(root)
    if action == "verify":
        return prepare(root)
    if os.getenv("APP_CONTROL_GPU_POLICY", "standalone") != "standalone" or os.getenv("PHI_V1_MODEL_PORT", "").lstrip("0") == "8091":
        raise RuntimeError("Managed GPU: media inference needs a reservation")
    src, dst, *options = args
    if action == "speech":
        lang, ffmpeg = options
        if lang not in ("de", "en", "tr", "it", "fr", "es"):
            raise ValueError("Unknown language")
        os.environ["LOCAL_AI_FFMPEG"] = str(Path(ffmpeg).resolve(strict=True))
        for entry in MODELS:
            if entry["file"].startswith("whisper-tiny/"):
                verify(root, entry["file"])
        import speech
        speech.transcribe(src, lang, dst)
    else:
        verify(root, {"cutout":"u2netp.onnx","scale":"sesr.onnx","erase":"lama.onnx"}[action])
        import vision
        vision.process(action, src, dst, *options)


if __name__ == "__main__":
    main(*sys.argv[1:])
'@
        'tools/media/speech.py' = @'
from pathlib import Path
import sys, subprocess, os
import numpy as np
from windowsml.runtime import Runtime, ExecutionTargetKind, ExecutionTargetPreference, Tokenizer
from windowsml.tasks import Tasks, AutomaticSpeechRecognitionMode, AutomaticSpeechRecognitionWaveformMetadata

def transcribe(path, language='de', dest=None):
    folder=Path(os.environ['LOCAL_AI_MODELS']) / 'whisper-tiny'
    source=Path(path).resolve(strict=True)
    if not source.is_file() or str(source).startswith('\\\\'): raise ValueError("Choose a local file.")
    if dest and Path(dest).exists():raise FileExistsError(dest)
    args=[os.environ['LOCAL_AI_FFMPEG'],'-nostdin','-v','error','-protocol_whitelist','file,pipe','-i',str(source),'-vn','-ar','16000','-ac','1','-f','s16le','pipe:1']
    transcript=[]
    with (Runtime() as rt,
          rt.create_target(ExecutionTargetKind.GPU,ExecutionTargetPreference.PERFORMANCE) as gpu,
          rt.create_cpu_target() as cpu,
          rt.load_model(str(folder)) as weights,
          Tokenizer.from_file(str(folder/'tokenizer.json')) as tokenizer,
          Tasks(rt) as tasks,
          tasks.create_automatic_speech_recognition_task(tokenizer) as asr,
          asr.create_configuration() as config):
        print(f"Windows ML | Whisper | {gpu.kind.name} | PID {os.getpid()}",flush=True)
        config.set_model(gpu,weights)
        config.language=language
        config.mode=AutomaticSpeechRecognitionMode.TRANSCRIBE
        config.validate()
        with asr.create_session(config) as session, subprocess.Popen(args,stdout=subprocess.PIPE,creationflags=subprocess.CREATE_NO_WINDOW) as decoder:
            try:
                while block:=decoder.stdout.read(30*16000*2):
                    if session.state.name=='RESET_REQUIRED':session.reset()
                    samples=np.frombuffer(block,dtype='<i2').astype('float32').reshape(1,-1)/32768
                    meta=AutomaticSpeechRecognitionWaveformMetadata(sample_rate=16000,valid_sample_count=samples.shape[1])
                    with rt.tensor_from_numpy(samples,target=cpu) as audio, session.transcribe_waveform(audio,meta) as stream:
                        for item in stream:
                            if item.fragment: pass  # Drain the stream without logging user speech.
                        result=stream.result
                        result.raise_for_error()
                        if result.finish_reason.name!='INPUT_COMPLETE':raise RuntimeError(result.finish_reason.name)
                        transcript.append(result.transcript.strip())
                        print()
                if decoder.wait()!=0:raise RuntimeError("Audio decoding failed.")
            finally:
                if decoder.poll() is None:decoder.kill()
    text="\n".join(transcript).strip()
    if not text:raise RuntimeError('No speech recognized.')
    if dest:
        with open(dest,'x',encoding='utf-8') as f:f.write(text+'\n')
    return text
if __name__=='__main__':transcribe(*sys.argv[1:])
'@
        'tools/media/vision.py' = @'
from pathlib import Path
import sys, os
import numpy as np
from PIL import Image, ImageOps
from devices import list_devices
import onnxruntime as ort

def compatible_lama(path):
    # This particular LaMa export applies a square Fourier matrix to batches
    # of column vectors. Use (A @ X.T).T to avoid rank-5 DirectML MatMul.
    import onnx, hashlib
    from onnx import helper as oh
    data=path.read_bytes()
    if hashlib.sha256(data).hexdigest()!='1faef5301d78db7dda502fe59966957ec4b79dd64e16f03ed96913c7a4eb68d6':
        raise ValueError('Unexpected LaMa export')
    model=onnx.load_from_string(data)
    del data
    nodes=[]
    for i,n in enumerate(model.graph.node):
        if n.op_type=='MatMul' and n.name.endswith(('MatMul_2','MatMul_3','MatMul_4','MatMul_5')):
            a,x=n.input
            p=f'dx{i}_'
            nodes.extend([
                oh.make_node('Shape',[x],[p+'shape']),
                oh.make_node('Flatten',[x],[p+'flat'],axis=3),
                oh.make_node('Gemm',[p+'flat',a],[p+'prod'],transB=1),
                oh.make_node('Reshape',[p+'prod',p+'shape'],list(n.output))
            ])
        else:nodes.append(n)
    del model.graph.node[:]
    model.graph.node.extend(nodes)
    return model.SerializeToString()

from functools import lru_cache
@lru_cache(maxsize=1)
def load(net):
    model=Path(os.environ['LOCAL_AI_MODELS'])/net
    adapters=[d for d in list_devices() if "Microsoft Basic" not in d[1]]
    if not adapters: raise RuntimeError("No hardware adapter found")
    index,name,luid=max(adapters,key=lambda d: ("RTX" in d[1], "Radeon RX" in d[1], "Arc" in d[1]))
    settings=ort.SessionOptions()
    settings.log_severity_level=3
    settings.enable_mem_pattern=False
    settings.execution_mode=ort.ExecutionMode.ORT_SEQUENTIAL
    if net!='lama.onnx':settings.add_session_config_entry("session.disable_cpu_ep_fallback","1")
    model_session=ort.InferenceSession(compatible_lama(model) if net=='lama.onnx' else str(model),sess_options=settings,providers=[("DmlExecutionProvider",{"device_id":index})])
    model_session.disable_fallback()
    if model_session.get_providers()[0]!='DmlExecutionProvider':raise RuntimeError("No DirectML")
    print(f"Windows ML ORT | DirectML | {name} | {luid} | PID {os.getpid()}",flush=True)
    return model_session

def infer(net,*arrays):
    model_session=load(net)
    feed={k.name:np.ascontiguousarray(a,np.float32) for k,a in zip(model_session.get_inputs(),arrays,strict=True)}
    result=model_session.run([model_session.get_outputs()[0].name],feed)[0]
    return result

def process(op,path,dest=None,mask_path=None):
    with Image.open(path) as image:
        if image.width*image.height>16000000: raise ValueError("Use an image up to 16 MP")
        original=ImageOps.exif_transpose(image)
        rgb=original.convert('RGB')
    if op=='cutout':
        a=np.asarray(rgb.resize((320,320),Image.Resampling.LANCZOS),np.float32)
        a=(a/max(1,float(a.max()))-[.485,.456,.406])/[.229,.224,.225]
        y=infer('u2netp.onnx',a.transpose(2,0,1)[None])[0,0]
        if not np.isfinite(y).all() or np.ptp(y)<1e-6: raise ValueError("Empty mask")
        mask=Image.fromarray(np.uint8(255*(y-y.min())/np.ptp(y))).resize(rgb.size,Image.Resampling.LANCZOS)
        rgb.putalpha(mask)
        print("Mask range",mask.getextrema(),"coverage",round(float((np.asarray(mask)>128).mean()),3))
        final=rgb
    elif op=='scale':
        w,h=rgb.size
        final=Image.new('RGB',(2*w,2*h))
        raw=np.pad(np.asarray(rgb),((16,256),(16,256),(0,0)),mode='edge')
        for y in range(0,h,224):
            for x in range(0,w,224):
                crop=raw[y:y+256,x:x+256]
                out=infer('sesr.onnx',crop.transpose(2,0,1)[None])[0]
                if out.shape!=(3,512,512) or not np.isfinite(out).all():raise ValueError('Invalid output')
                patch=out[:,32:32+min(224,w-x)*2,32:32+min(224,h-y)*2]
                final.paste(Image.fromarray(np.uint8(patch.transpose(1,2,0).clip(0,255))),(x*2,y*2))
        if 'A' in original.getbands():final.putalpha(original.getchannel('A').resize(final.size))
        print("2x",rgb.size,final.size,"range",final.getextrema())
    elif op=='erase':
        if mask_path:
            with Image.open(mask_path) as m:
                if m.size!=rgb.size:raise ValueError("Mask size must match the image.")
                mask=m.convert('L').point(lambda n:255 if n>127 else 0)
        else:raise ValueError("Choose a black and white mask.")
        if mask.getextrema()!=(0,255):raise ValueError("Mask must include black and white pixels.")
        a=np.asarray(rgb.resize((512,512)),np.float32)/255
        m=np.asarray(mask.resize((512,512),Image.Resampling.NEAREST),np.float32)/255
        if m.max()==0: raise ValueError("Selection too small.")
        out=infer('lama.onnx',a.transpose(2,0,1)[None],m[None,None])[0]
        if not np.isfinite(out).all() or np.ptp(out)<2: raise ValueError('Invalid erase output')
        reconstruction=Image.fromarray(np.uint8(out.transpose(1,2,0).clip(0,255))).resize(rgb.size)
        final=Image.composite(reconstruction,rgb,mask)
        if np.array_equal(np.asarray(final),np.asarray(rgb)): raise ValueError("No pixels changed")
        if 'A' in original.getbands():final.putalpha(original.getchannel('A'))
        print("LaMa",final.size,mask.getbbox())
    else: raise ValueError("Use scale, erase or cutout")
    if dest:
        with open(dest,'xb') as f:final.save(f,format='PNG')
if __name__=='__main__':
    process(*sys.argv[1:])
'@
    }
    $destinationFull=[IO.Path]::GetFullPath($Destination)
    foreach ($pair in $payload.GetEnumerator()) {
        $path = [IO.Path]::GetFullPath((Join-Path $Destination $pair.Key))
        if (!$path.StartsWith($destinationFull+[IO.Path]::DirectorySeparatorChar)) { throw 'Embedded file path escapes the workspace.' }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        if ($path.EndsWith('.png')) {
            [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($pair.Value))
        } else {
            [IO.File]::WriteAllText($path,$pair.Value,[Text.UTF8Encoding]::new($false))
        }
    }
}

function Get-AIPageState([string]$Rule) {
    if ([string]::IsNullOrWhiteSpace($Rule)) { return 'No filter' }
    $mode,$items=$Rule.Split(':',2)
    if (!$items -or $mode -notin 'hide','showonly') { return 'Unknown filter' }
    $listed='aicomponents' -in @($items.Split(';')|ForEach-Object {$_.Trim()})
    if (($mode -eq 'hide') -eq $listed) { return 'Hidden' }
    return 'Allowed by filter'
}
function Get-AIStoreApps {
    [ordered]@{
        'Microsoft.Copilot'='9NHT9RB2F4HD'
        'Microsoft.MicrosoftOfficeHub'='9WZDNCRD29V9'
    }
}
function Test-AIRegistration([string]$Name) {
    $registered=@(Get-AppxPackage -Name $Name -ErrorAction Stop | Where-Object { $_.Name -eq $Name -and $_.Status -eq 'Ok' })
    return ($registered.Count -gt 0)
}
function Install-StoreProduct([string]$Id,[string]$Name) {
    $allowed=Get-AIStoreApps
    $allowed['Microsoft.AIDevGallery']='9N9PN1MM3BD5'
    if (!$allowed.Contains($Name) -or $allowed[$Name] -cne $Id) { throw 'Unexpected Microsoft Store product.' }
    if (Test-AIRegistration $Name) {return}
    $winget=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path -LiteralPath $winget) {
        $messages=& $winget install --id $Id --exact --source msstore --accept-source-agreements 2>&1
        $code=$LASTEXITCODE
        if (Test-AIRegistration $Name) {return}
        $hex='0x{0:X8}' -f [int]$code
        if ($hex -eq '0x8A15005E' -or ($messages -join ' ') -match '0x8a15005e') {
            Write-Warning 'WinGet rejected the Store source certificate (0x8A15005E). Check the clock and update App Installer. Certificate checks remain enabled. Use the Store dialog if available.'
        } elseif ($code -ne 0) {
            throw "WinGet failed ($hex). Check Microsoft Store availability and app permissions."
        }
    }
    $link="ms-windows-store://pdp/?ProductId=$Id"
    Write-Host "Microsoft Store: $link"
    if (![Environment]::UserInteractive -or $Host.Name -eq 'ServerRemoteHost' -or [Console]::IsInputRedirected) {
        throw 'Manual Store confirmation needed. Open the link in a signed-in desktop session.'
    }
    if (!(Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction Stop|Where-Object Status -eq 'Ok')) {
        throw 'Microsoft Store is missing or unavailable. Repair Microsoft Store in Windows first.'
    }
    Start-Process -FilePath $link -ErrorAction Stop
    Write-Host "Choose Install for $Name in Microsoft Store. Checking registration for up to three minutes."
    for ($i=0;$i -lt 60;$i++) {
        if (Test-AIRegistration $Name) {return}
        Start-Sleep -Seconds 3
    }
    if (!(Test-AIRegistration $Name)) {throw 'Installation unconfirmed. Finish in Store, then run Check.'}
}
function Restore-AIStoreApps([string[]]$Names) {
    $script:storeFailures=@()
    $script:storeDeclined=@()
    $store=Get-AIStoreApps
    foreach ($name in $Names) {
        if (!$store.Contains($name)) {throw "Unknown Store package"}
        try {
            if (Test-AIRegistration $name) { Write-Host "$name already registered."; continue }
            $id=$store[$name]
            Write-Host "Optional: $name ($id). This app can use cloud services and is independent of local model readiness."
            if (!$Yes -and (Read-Host "Install $name using WinGet or Microsoft Store and accept Store source terms? [y/N]") -notin 'y','yes','j','ja') { $script:storeDeclined+=$name; continue }
            Install-StoreProduct -Id $id -Name $name
            Write-Host "Registered: $name"
        } catch {
            $script:storeFailures+=$name
            Write-Warning "$name unavailable: $($_.Exception.Message) https://apps.microsoft.com/detail/$($store[$name])"
        }
    }
}
function Restore-AISystemPackages {
    $families=@('MicrosoftWindows.Client.CoreAI_cw5n1h2txyewy','Microsoft.WindowsWorkload.CBS_8wekyb3d8bbwe')
    $aix=Join-Path $env:SystemRoot 'SystemApps\MicrosoftWindows.Client.AIX_cw5n1h2txyewy\AppxManifest.xml'
    if (Test-Path -LiteralPath $aix) { $families+='MicrosoftWindows.Client.AIX_cw5n1h2txyewy' }
    else {Write-Host 'Client.AIX manifest unavailable. Checking staged packages and Windows Update.'}
    $fabric=Get-ChildItem -LiteralPath (Join-Path $env:SystemRoot 'SystemApps') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^Microsoft\.AIFabric\.CBS(\.\d+){2,4}_8wekyb3d8bbwe$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'AppxManifest.xml')) } |
        Sort-Object { [version]($_.Name.Split('_')[0] -replace '^Microsoft\.AIFabric\.CBS\.','') } -Descending | Select-Object -First 1
    if ($fabric) { $families+=$fabric.Name }
    # Discover versioned families from this build. Never copy another account's files.
    try {
        $staged=Get-AppxPackage -AllUsers -PackageTypeFilter Main,Framework,Optional -ErrorAction Stop
        foreach ($p in $staged) {
            if ($p.IsResourcePackage -or $p.SignatureKind -notin 'System','Store' -or $p.Status -ne 'Ok' -or
                $p.PackageFamilyName -notmatch '_(8wekyb3d8bbwe|cw5n1h2txyewy)$') {continue}
            if ($p.Name -match '^(MicrosoftWindows\.Client\.AIX|Microsoft\.AIFabric\.CBS|WindowsWorkload\.(Manager|SessionManager|PSTokenizerShared|PSTokenizer|WinMLShared|ImageLLMAdapter|LanguageModel|Data\.LanguageModel|Data\.PhiSilica|TextRecognition|Data\.ImageCreation|Data\.ImageProcessing))(\.|$)') {
                $families+=$p.PackageFamilyName
            }
        }
    } catch { Write-Host 'Staged package inventory requires admin rights. Checking known system families and Windows delivery.' }
    foreach ($family in ($families | Select-Object -Unique)) {
        $name=$family.Split('_')[0]
        try {
            if (Test-AIRegistration $name) {continue}
            $manifest=Join-Path $env:SystemRoot "SystemApps\$family\AppxManifest.xml"
            if (Test-Path -LiteralPath $manifest) {
                Add-AppxPackage -Register $manifest -DisableDevelopmentMode -ErrorAction Stop
            } else {
                Add-AppxPackage -RegisterByFamilyName -MainPackage $family -ErrorAction Stop
            }
            if (!(Test-AIRegistration $name)) {throw 'Package still missing after registration.'}
            Write-Host "Restored for this user: $name"
        } catch { Write-Warning "$name registration: $($_.Exception.Message) Check Windows Update for a compatible payload." }
    }
}

function Get-TextImagePrivacy {
    $privacy='SOFTWARE\Policies\Microsoft\Windows\AppPrivacy'
    $consent='SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore'
    foreach ($sub in 'systemAIModels','generativeAI') {
        $name=if($sub -eq 'systemAIModels'){'LetAppsAccessSystemAIModels'}else{'LetAppsAccessGenerativeAI'}
        foreach($scope in 'HKLM','HKCU') {
            $locations=,@("$($scope):\$consent\$sub",'Value','Allow','Consent')
            if ($scope -eq 'HKLM') { $locations+=,@("$($scope):\$privacy",$name,$null,'Policy') }
            foreach($item in $locations) {
                $path,$value,$target,$type=$item
                $key=Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
                $present=$null -ne $key -and $key.GetValueNames() -contains $value
                $current=if($present){$key.GetValue($value)}
                $kind=if ($present){$key.GetValueKind($value).ToString()}
                $blocked=if ($type -eq 'Policy') { $kind -eq 'DWord' -and $current -eq 2 } else { $kind -eq 'String' -and $current -eq 'Deny' }
                [pscustomobject]@{Path=$path;Name=$value;Scope=$scope;Category=$sub;Role=$type;Present=$present;Value=$current;Kind=$kind;Target=$target;Blocked=$blocked}
            }
        }
    }
}
function Test-PrivacyGuard {
    try {
        $reasons=[Collections.Generic.List[string]]::new()
        if (($(if($script:readSnapshot.Win32_ComputerSystem){$script:readSnapshot.Win32_ComputerSystem}else{Get-CimInstance Win32_ComputerSystem -ErrorAction Stop})).PartOfDomain) { $reasons.Add('domain policy') }
        $ds=& "$env:SystemRoot\System32\dsregcmd.exe" /status
        if ($LASTEXITCODE -ne 0 -or !($ds -match '^\s*AzureAdJoined\s*:\s*NO\s*$') -or !($ds -match '^\s*DomainJoined\s*:\s*NO\s*$')) { $reasons.Add('join status') }
        if ($ds -match '^\s*(EnterpriseJoined|WorkplaceJoined)\s*:\s*YES\s*$|^\s*MdmUrl\s*:\s*\S+') { $reasons.Add('work account') }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Provisioning\OMADM\Accounts\*') { $reasons.Add('MDM account') }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Enrollments') {
            $active=@(Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Enrollments' -ErrorAction Stop | ForEach-Object {Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction Stop} | Where-Object {$_.EnrollmentState -eq 1 -and ($_.ProviderID -eq 'MS DM Server' -or $_.DiscoveryServiceFullURL)})
            if ($active.Count) { $reasons.Add('enrollment') }
        }
        foreach($path in 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Privacy','HKCU:\SOFTWARE\Microsoft\PolicyManager\current\user\Privacy') {
            if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path).GetValueNames() -match '^LetAppsAccess(SystemAIModels|GenerativeAI)')) { $reasons.Add('managed AI policy') }
        }
        foreach($file in "$env:SystemRoot\System32\GroupPolicy\Machine\Registry.pol","$env:SystemRoot\System32\GroupPolicy\User\Registry.pol") {
            if (Test-Path -LiteralPath $file) {
                $content=[Text.Encoding]::Unicode.GetString([IO.File]::ReadAllBytes($file))
                if ($content -match 'LetAppsAccess(SystemAIModels|GenerativeAI)') { $reasons.Add('local policy file') }
            }
        }
        return $reasons
    } catch { return "management status unknown" }
}
function Enable-TextImagePrivacy([string[]]$Scopes) {
    $scopeRows=@(Get-TextImagePrivacy)
    $todo=@($scopeRows|Where-Object { $_.Blocked -and $_.Scope -in $Scopes })
    if (!$todo.Count) {Write-Host 'No forced text and image generation block detected.';return}
    $gates=@(Test-PrivacyGuard)
    if ($gates.Count) {throw "Review managed settings before repair: $($gates -join ', ')"}
    $elevated=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (!$elevated -and $todo.Scope -contains 'HKLM') { throw 'Administrator rights are needed for machine consent.' }
    $store=Join-Path $root 'backups'
    [void][IO.Directory]::CreateDirectory($store)
    $file=Join-Path $store ('ai-consent-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8)+'.json')
    $bytes=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $todo -Depth 4))
    $stream=[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length) } finally { $stream.Dispose() }
    if (@(Get-Content $file -Raw|ConvertFrom-Json).Count -ne $todo.Count){throw 'Backup verification failed.'}
    Write-Host ('Privacy snapshot: '+[IO.Path]::GetFileName($file))
    $written=[Collections.Generic.List[object]]::new()
    try {
        foreach ($row in $todo) {
            $key=Get-Item -LiteralPath $row.Path -ErrorAction Stop
            if ($key.GetValue($row.Name) -ne $row.Value -or $key.GetValueKind($row.Name).ToString() -ne $row.Kind) { throw 'Windows changed while checking consent. Try again.' }
            if ($row.Role -eq 'Policy') { Remove-ItemProperty -LiteralPath $row.Path -Name $row.Name -ErrorAction Stop }
            else { Set-ItemProperty -LiteralPath $row.Path -Name $row.Name -Value $row.Target -ErrorAction Stop }
            $written.Add($row)
            if ((Get-Item -LiteralPath $row.Path).GetValue($row.Name) -ne $row.Target) {throw "Windows did not apply $($row.Category)."}
        }
        Write-Host "Restored $($written.Count) text and image generation settings. Per-app choices and Recall were preserved."
    } catch {
        $problem=$_
        $written.Reverse()
        foreach ($row in $written) {
            try {
                if ((Get-Item -LiteralPath $row.Path).GetValue($row.Name) -eq $row.Target) {
                    [void](New-ItemProperty -LiteralPath $row.Path -Name $row.Name -Value $row.Value -PropertyType $row.Kind -Force -ErrorAction Stop)
                }
            } catch { Write-Warning "Restore failed for $($row.Category). See $file" }
        }
        throw $problem
    }
}

function Get-AIInventory {
    $base='SOFTWARE\Microsoft\Windows\CurrentVersion'
    $pageKey="$base\Policies\Explorer"
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $flags=[ordered]@{}
    foreach ($scope in 'HKLM','HKCU') {
        $path=$scope+':\'+$pageKey
        $flags[$scope]=(Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue).SettingsPageVisibility
    }
    $status=[ordered]@{}
    $names='WSAIFabricSvc','AppXSvc','ClipSVC','InstallService','BITS','DoSvc','wuauserv','CryptSvc'
    $services=@{}
    foreach ($svc in @(Get-Service -Name $names -ErrorAction SilentlyContinue)) {if ($svc) {$services[$svc.Name]=$svc}}
    foreach ($name in $names) {
        $entry=$services[$name]
        $status[$name]=if (!$entry){'Missing'}elseif($entry.StartType -eq 'Disabled'){'Disabled'}else{"$($entry.Status) / $($entry.StartType)"}
    }
    $apps=@()
    $appError=$null
    try { $apps=@(Get-PhiPackages | Where-Object { $_.Name -match '^(MicrosoftWindows\.Client\.(CoreAI|AIX)|Microsoft\.Copilot$|Microsoft\.MicrosoftOfficeHub$|Microsoft\.AIFabric\.CBS|Microsoft\.WindowsWorkload|WindowsWorkload\.|Microsoft\.Aion|Microsoft\.WindowsAppRuntime\.|Microsoft\.DesktopAppInstaller)' }) }
    catch { $appError=$_.Exception.Message }
    $eol="HKLM:\$base\Appx\AppxAllUserStore\EndOfLife\$sid"
    $removed='No matching marker found'
    try {
        if (Test-Path -LiteralPath $eol -ErrorAction Stop) {
            if (Get-ChildItem -LiteralPath $eol -ErrorAction Stop | Where-Object PSChildName -like 'MicrosoftWindows.Client.CoreAI_*') { $removed='Removal marker found' }
        }
    } catch { $removed='Unknown (access restricted)' }
    $cv=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $current=[int]$cv.CurrentBuildNumber
    $paused=(Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' -ErrorAction SilentlyContinue).PauseUpdatesExpiryTime
    $until=[DateTimeOffset]::MinValue
    $blocked=[DateTimeOffset]::TryParse([string]$paused,[ref]$until) -and $until -gt [DateTimeOffset]::Now
    $reboot=(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
    $deviceFlag=(Get-ItemProperty -LiteralPath "HKLM:\$base\AppModelUnlock" -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
    $governed=@(Test-PrivacyGuard).Count -gt 0
    $storeApps=Get-AIStoreApps
    $missingApps=@()
    if (!$appError) {
        foreach ($app in $storeApps.Keys) {
            if (!($apps | Where-Object { $_.Name -eq $app -and $_.Status -eq 'Ok' })) { $missingApps+=$app }
        }
    }
    $systemPkgs=@($apps | Where-Object Name -eq 'MicrosoftWindows.Client.CoreAI')
    $lm=@($apps|Where-Object Name -match '^WindowsWorkload\.(Data\.LanguageModel|LanguageModel)(\.|$)')
    $pkgState=if ($appError) {'Unknown: package query failed'}elseif(!$systemPkgs.Count){'Not registered for this user'}else{[string]$systemPkgs[0].Status}
    $installed=if ($appError) {'Unknown'}elseif ($lm.Count){($lm.Name -join ', ')}else{'No matching per-user workload. Check Windows AI components.'}
    [pscustomobject]@{
        Build=$current;Revision=$cv.UBR;Release=$cv.DisplayVersion;Filters=$flags;Services=$status;Managed=$governed
        FabricMissing=!($apps.Name -match '^Microsoft\.AIFabric\.CBS(\.|$)')
        Privacy=@(Get-TextImagePrivacy | Where-Object Blocked);MissingApps=$missingApps
        Core=$pkgState;Removal=$removed;Workloads=$installed;UpdatePaused=$blocked;Restart=$reboot
        DeveloperMode=if($deviceFlag -eq 1){'On'}elseif($deviceFlag -eq 0){'Off'}else{'Not explicitly enabled'}
        NotepadDisabled=((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\WindowsNotepad' -ErrorAction SilentlyContinue).DisableAIFeatures -eq 1)
        SettingsVisible=if (@($flags.Values|ForEach-Object{Get-AIPageState $_}) -contains 'Hidden') {'Hidden by policy'}else{'No explicit hide detected'}
    }
}
function Show-WindowsAI($Info) {
    Write-Host 'WINDOWS AI   /   DEVICE AND COMPONENTS' -ForegroundColor Cyan
    Write-Host ("Windows {0}  /  {1}.{2}   Update paused: {3}   Restart pending: {4}" -f $Info.Release,$Info.Build,$Info.Revision,$Info.UpdatePaused,$Info.Restart)
    Write-Host "Settings > System > AI components: $($Info.SettingsVisible)"
    foreach ($row in $Info.Privacy) {Write-Host "Text and image generation blocked: $($row.Scope) $($row.Category) $($row.Name)" -ForegroundColor Yellow}
    if (Test-Path -LiteralPath "$cache/phi4-mini-winml/model/model.onnx.data") {Write-Host 'Phi-4 Mini local weights found. Verify tests inference.'}
    if ($Info.MissingApps.Count) {Write-Host "Optional Store apps missing (menu R): $($Info.MissingApps -join ', ')"}
    Write-Host "CoreAI: $($Info.Core)   /   $($Info.Removal)"
    if ($Info.FabricMissing -and $Info.Core -notlike 'Unknown*') {Write-Host 'AI Fabric CBS is not registered. Availability depends on Windows build.'}
    Write-Host "Model package evidence: $($Info.Workloads)"
    Write-Host "Developer Mode: $($Info.DeveloperMode)   /   Notepad AI policy disabled: $($Info.NotepadDisabled)"
    foreach ($key in $Info.Services.Keys) {
        if ($key -eq 'WSAIFabricSvc' -or $Info.Services[$key] -in 'Disabled','Missing') { Write-Host "$key : $($Info.Services[$key])" }
    }
    Write-Host 'A stopped trigger-start service is normal. Recall, Copilot and Notepad preferences are separate from Phi Silica.'
    if ($Info.Managed) { Write-Warning 'Management indicators detected. Local policy changes are skipped.' }
    if ($Info.Build -lt 26100) { Write-Warning 'Use stable Windows Update first. The native test needs build 26100 or later.' }
    if ($Info.Restart) { Write-Warning 'A Windows restart is pending. Restart and run Verify afterwards.' }
    if ($Info.UpdatePaused) { Write-Warning 'Resume updates in Windows Update if you want to receive missing components.' }
    if ($Info.Removal -eq 'Removal marker found') { Write-Warning 'CoreAI removal marker detected. Windows servicing may need to restore the payload.' }
    if ($Info.DeveloperMode -ne 'On') { Write-Host 'GPU access or local test-package registration may require Developer Mode. Check Settings > System > For developers.' }
    Write-Host 'GPU preview: check Developer Mode, the manufacturer driver and Windows build 26300.8553+ on Experimental. See menu 8 for requirements.'
    Write-Host "Recommended channel: $(Get-ChannelAdvice $Info.Build)"
}
function Save-WindowsAIState($Info) {
    $backupPath=Join-Path $root 'backups'
    [void][IO.Directory]::CreateDirectory($backupPath)
    $name='windows-ai-'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[Guid]::NewGuid().ToString('N').Substring(0,6)+'.json'
    $path=Join-Path $backupPath $name
    $snapshot=[Text.UTF8Encoding]::new($false).GetBytes(($Info | ConvertTo-Json -Depth 6))
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($snapshot,0,$snapshot.Length) } finally { $stream.Dispose() }
    if (!(Get-Content -LiteralPath $path -Raw|ConvertFrom-Json).Services) { throw 'Could not verify the settings snapshot.' }
    Write-Host "Settings snapshot: $name" -ForegroundColor DarkCyan
    Get-ChildItem -LiteralPath $backupPath -Filter 'windows-ai-*.json' | Sort-Object LastWriteTime -Descending |
        Select-Object -Skip 20 | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
}
function Repair-WindowsAI($Info,[switch]$MachineOnly) {
    $admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $changed=$false
    $targets=@('WSAIFabricSvc','wuauserv','BITS','AppXSvc','ClipSVC','InstallService','DoSvc','CryptSvc')
    $blocked=@($targets | Where-Object { $Info.Services[$_] -eq 'Disabled' })
    $hidden=@('HKLM','HKCU'|Where-Object { $Info.Filters[$_] -eq 'hide:aicomponents' })
    if ($MachineOnly) {
        if (!$admin) { throw 'Administrator rights are required for machine repair.' }
        $hidden=@($hidden | Where-Object { $_ -eq 'HKLM' })
    }
    $denials=@($Info.Privacy | Where-Object { !$MachineOnly -or $_.Scope -eq 'HKLM' })
    $machineConsent=$denials.Scope -contains 'HKLM'
    if ($blocked.Count -or $hidden.Count -or $denials.Count) {
        if ($Info.Managed) { Write-Warning 'Ask your administrator to review AI privacy, disabled Windows services or hidden Settings pages.' }
        else {
            if (!$admin -and ($blocked.Count -or 'HKLM' -in $hidden -or $machineConsent)) {
                Write-Host "Disabled services: $($blocked -join ', '). Machine AI page filter: $('HKLM' -in $hidden)"
                Write-Host 'Only machine repairs require elevation. The elevated window checks again and asks for REPAIR. User setup stays here.'
                if (!$Yes -and (Read-Host 'Open an administrator window to review these repairs? [y/N]') -in 'y','yes','j','ja') {
                    try {
                        if (!$PSCommandPath -or !(Test-Path -LiteralPath $PSCommandPath -PathType Leaf)) { throw 'Save Start.ps1 locally first.' }
                        $hostExe=Join-Path $PSHOME 'pwsh.exe'
                        $child=Start-Process -FilePath $hostExe -Verb RunAs -ArgumentList ('-NoProfile -File "' + $PSCommandPath + '" -Action MachineRepair') -PassThru -Wait
                        if ($child.ExitCode) { Write-Warning 'The administrator step did not finish. Check services again.' }
                    } catch { Write-Warning "Machine repairs skipped: $($_.Exception.Message)" }
                }

            }
            $permit=$false
            $editable=@($hidden | Where-Object { $_ -eq 'HKCU' -or $admin })
            $scopes=if ($MachineOnly) {'HKLM'} elseif ($admin) {'HKLM','HKCU'} else {'HKCU'}
            $privacyFixes=@($denials|Where-Object {$_.Scope -in $scopes})
            if (($admin -and $blocked.Count) -or $editable.Count -or $privacyFixes.Count) {
                foreach ($entry in $privacyFixes) { Write-Host "Enable text and image generation: $($entry.Scope) $($entry.Category) / $($entry.Name). Apps can request access. Recall stays unchanged." }
                Write-Host "Disabled services: $($blocked -join ', '). Hidden AI page: $($hidden -join ', ')."
                $permit=$RepairDisabled -or (!$Yes -and (Read-Host 'Type REPAIR to apply the listed AI repairs including indicated privacy changes') -ceq 'REPAIR')
            }
            if ($permit) {
                if ($privacyFixes.Count) {
                    try { Enable-TextImagePrivacy -Scopes $scopes }
                    catch {Write-Warning "Privacy settings: $($_.Exception.Message)"}
                }
                if ($admin) {
                    foreach ($svc in $blocked) {
                        try {
                            if ((Get-Service -Name $svc).StartType -eq 'Disabled') {
                                Set-Service -Name $svc -StartupType Manual -ErrorAction Stop
                                $changed=$true
                                Write-Host "Restored demand start: $svc"
                            }
                        } catch { Write-Warning "$svc : $($_.Exception.Message)" }
                    }
                }
                foreach ($scope in $editable) {
                    $path=$scope+':\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
                    try {
                        if ((Get-ItemPropertyValue -LiteralPath $path -Name SettingsPageVisibility) -eq 'hide:aicomponents') {
                            Remove-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -ErrorAction Stop
                            $changed=$true
                            Write-Host "Restored AI components visibility ($scope)."
                        }
                    } catch { Write-Warning $_.Exception.Message }
                }
            }
        }
    }
    if ($MachineOnly) { return }
    if ($Info.Services['WSAIFabricSvc'] -like 'Stopped*' -or ($admin -and $changed)) {
        try {
            $service=Get-Service -Name WSAIFabricSvc -ErrorAction Stop
            if (!$Info.Managed -and $service.StartType -ne 'Disabled' -and $service.Status -eq 'Stopped' -and $admin) { Start-Service -Name WSAIFabricSvc -ErrorAction Stop }
        } catch { Write-Warning "Windows AI service: $($_.Exception.Message)" }
    }
    if (!$Info.Managed -and $Info.Core -ne 'Unknown: package query failed' -and $Info.Build -ge 26100) {
        Restore-AISystemPackages
    }
}

function Request-AIUpdates {
    Write-Host 'Windows Update will scan for applicable AI items only. OS upgrades and drivers remain in Settings.'
    $session=New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID='Windows AI Setup'
    $search=$session.CreateUpdateSearcher()
    $scan=$search.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
    $set=New-Object -ComObject Microsoft.Update.UpdateColl
    foreach($item in $scan.Updates){
        if ($item.Title -notmatch '(?i)\b(Phi Silica|Windows AI component[s]?|WindowsWorkload\.(?:Data\.)?LanguageModel|Windows AI (?:Image Processing|Image Creation|Text Recognition)|Windows AI Fabric)\b' -or
            $item.Title -match '(?i)preview|insider|feature update|cumulative update|driver|security update') {continue}
        Write-Host ('  Offered by Windows Update: '+$item.Title)
        if ($item.EulaAccepted -and !$item.InstallationBehavior.CanRequestUserInput) { [void]$set.Add($item) }
        else { Write-Host '  This package needs interactive consent in Windows Update.' }
    }
    if (!$set.Count) { Write-Host 'No automatic AI update is offered. Windows AI can also deliver the model on demand.';return }
    if (!$Yes -and (Read-Host 'Install just the eligible AI updates shown above? [y/N]') -notin @('y','yes','ja','j')) { return }
    $download=$session.CreateUpdateDownloader()
    $download.Updates=$set
    $got=$download.Download()
    if ($got.ResultCode -ne 2) { throw "Windows AI download incomplete: $($got.ResultCode). Try Windows Update." }
    $installer=$session.CreateUpdateInstaller()
    $installer.Updates=$set
    $done=$installer.Install()
    if ($done.RebootRequired) { Write-Warning 'Windows requires a restart. Restart and run Verify.' }
    if ($done.ResultCode -ne 2) { throw "AI component installation did not fully complete. Code $($done.ResultCode)." }
}
function Start-RepairPhase($Info) {
    Save-WindowsAIState $Info
    Repair-WindowsAI $Info
    $Info=Get-AIInventory
    if ($Info.Build -ge 26100 -and !$Info.UpdatePaused -and !$Info.Restart -and !$Info.Managed -and
        ($Info.Core -ne 'Ok' -or $Info.FabricMissing -or $Info.Workloads -like 'No matching*' -or $Info.Services['WSAIFabricSvc'] -in 'Disabled','Missing')) {
        try { Request-AIUpdates } catch { Write-Warning "Windows Update scan: $($_.Exception.Message)" }
    }
    $after=Get-AIInventory
    Write-Host "After repair: CoreAI $($after.Core)   /   Windows AI service $($after.Services['WSAIFabricSvc'])"
    Write-Host "AI components: $($after.SettingsVisible)   /   $($after.Workloads)"
    foreach ($row in $after.Privacy) {Write-Warning "Still blocked: $($row.Scope) $($row.Category). Review Settings > Privacy & security > Text and image generation."}
    if ($after.Core -ne 'Ok' -or $after.Services['WSAIFabricSvc'] -eq 'Missing') {
        Write-Warning 'If servicing files are missing, use Settings > System > Recovery > Fix problems using Windows Update. Retry Setup after the restart.'
    }
}
function Get-WindowsModelState {
    $script:apiState='Unknown: verification bridge is not registered'
    if (!(Test-Registered)) { return }
    $alias=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\PhiSilicaRTXApp.exe'
    $nonce=[guid]::NewGuid().ToString('N')
    $jobDir=if ($workspace) {$workspace} else { Join-Path $root "state-$nonce" }
    [void][IO.Directory]::CreateDirectory($jobDir)
    $job=Join-Path $jobDir "$nonce-in.json"
    $reply=Join-Path $jobDir "$nonce-out.json"
    try {
        Set-Content -LiteralPath $job '{"Mode":"status","Prompt":""}' -Encoding utf8NoBOM
        Invoke-LocalProcess $alias @('--model-request',$job,$reply) -Timeout 45
        $data=Get-Content -LiteralPath $reply -Raw|ConvertFrom-Json
        $script:apiState=($data|Where-Object Operation -eq 'GetReadyState' | Select-Object -Last 1).Status
        if (!$script:apiState) { $script:apiState='Unknown: no state returned by Windows' }
    } catch { $script:apiState='Unavailable: '+$_.Exception.Message }
    finally {
        foreach ($file in $job,$reply) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue } }
        if (!$workspace -and (Test-Path -LiteralPath $jobDir)) { Remove-Item -LiteralPath $jobDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}
function Show-WindowsSettings([switch]$ReportOnly) {
    $info=Get-AIInventory
    Show-WindowsAI $info
    Get-WindowsModelState
    Write-Host "Phi Silica readiness: $script:apiState"
    Write-Host 'Ready = Windows reports the model available. Verify also checks whether it can generate.'
    if ($ReportOnly) { return }
    Write-Host '  1  AI components     2  Windows Update     3  For developers     4  Recovery'
    Write-Host '  5  Installed apps    6  Preview channels   Enter  Back'
    switch(Read-Host 'Choose'){
        '1'{Start-Process 'ms-settings:aicomponents'}
        '2'{Start-Process 'ms-settings:windowsupdate'}
        '3'{Start-Process 'ms-settings:developers'}
        '4'{Start-Process 'ms-settings:recovery'}
        '5'{Start-Process 'ms-settings:appsfeatures'}
        '6'{Start-ChannelHelper}
    }
}


function Get-ActivationEvidence($Checks) {
    $outcome=@($Checks | Where-Object Operation -eq 'generate') | Select-Object -Last 1
    $initial=($Checks | Where-Object Operation -eq 'GetReadyState' | Select-Object -Last 1).Status
    $prepared=($Checks | Where-Object Operation -eq 'EnsureReadyAsync' | Select-Object -Last 1).Status
    $created=($Checks | Where-Object Operation -eq 'CreateAsync' | Select-Object -Last 1).Status
    $script:apiState=if ($initial) { $initial } else { 'Unknown' }
    if ($prepared) { $script:apiState+=" -> prepare: $prepared" }
    if ($created -eq 'Ready') { $script:apiState+=' -> session opened' }
    if ($created -eq 'Ready' -and $outcome.Status -in @('Complete','Completed','Success','Ready') -and $outcome.Text -match '\b7\b') {
        return 'Phi Silica generated a verified response using the Windows API.'
    }
    if ($initial -eq 'CapabilityMissing') {
        throw 'CapabilityMissing: the Windows AI API denied access to this app. Verify that the current test package is registered with systemAIModels and that your build, driver and account qualify. After a pending restart, run Verify again.'
    }
    if ($initial -match 'NotSupported|Unsupported') { throw "Windows AI returned $initial. Check Windows build, driver, supported hardware and model rollout." }
    if ($initial -eq 'DisabledByPolicy') { throw 'Windows reports the feature disabled by policy.' }
    $last=@($Checks | Where-Object { $_.Status -match '^0x|error|failed|unsupported|timeout|denied|blocked' }) | Select-Object -Last 1
    if ($last) { throw "$($last.Operation): $($last.Status) $($last.Text)" }
    if ($initial -eq 'NotReady' -and !$created) { throw "Phi Silica is not ready. Preparation: $prepared. Check AI components and Windows Update." }
    if ($initial -eq 'Ready' -and !$created) { throw 'Windows reports Ready, but a model session could not be opened.' }
    if ($outcome) { throw "Windows returned status $($outcome.Status). The generation check did not confirm the expected number." }
    throw "No generation result. Windows AI state: $initial. Model preparation: $prepared."
}
function Get-AvailabilityRows($State) {
    foreach ($row in @(
        @('Phi Silica','Windows AI','Native Windows AI responded.'),
        @('Phi-3 Mini','Windows ML','Local generation succeeded.'),
        @('Phi-4 Mini','Windows ML','Local generation succeeded.'),
        @('Aion','Microsoft preview / WebGPU','Aion returned a test response.')
    )) {
        $name,$engine,$reason=$row
        $ready='NOT TESTED'
        if ($name -eq 'Phi-4 Mini' -and !($State.Keys -like 'Phi-4 Mini / *')) {continue}
        $keys=if ($name -eq 'Phi-4 Mini') { @('Phi-4 Mini / Windows ML','Phi-4 Mini / WinML DirectML','Phi-4 Mini / WinML CPU') }elseif ($name -eq 'Aion') { @('Aion Preview','Aion WebGPU') }elseif ($name -eq 'Phi-3 Mini') { @('Windows ML','WinML DirectML','WinML CPU' ) }else{ @($name) }
        $used=@($keys | Where-Object { $State.Contains($_) })
        $working=@($used | Where-Object { $State[$_] -eq 'Passed' })
        $failed=@($used | Where-Object { $State[$_] -like 'Failed*' })
        $details=@(foreach($k in $used) { if ($State[$k] -ne 'Passed') { "$k - $($State[$k])" } })
        if ($working.Count) {
            $ready='YES'
            if ($name -ne 'Phi Silica') {
                $engine=($working -replace '^Phi-4 Mini / ','') -join ' + '
                if ($engine -eq 'Aion WebGPU') { $engine+=' (fallback)' }
            }
            if ($name -eq 'Phi-4 Mini' -and $script:miniFourQuality) { $reason+=' Answer check: '+$script:miniFourQuality }
            if ($name -eq 'Phi-3 Mini' -and $script:phiQuality) { $reason+=' Answer check: '+$script:phiQuality }
            if ($name -eq 'Phi Silica' -and $script:repairNote) { $reason+=' '+$script:repairNote }
            if ($details.Count) { $reason+=' '+($details -join ' / ') }
        } elseif ($failed.Count) {
            $ready='NO'
            $reason=$details -join ' / '
        } else { $reason=if ($details.Count) { $details -join ' / ' } else { 'Not selected for this run.' } }
        [pscustomobject]@{Model=$name;Usable=$ready;Runtime=$engine;Evidence=$reason}
    }
}
function Show-Availability($State,[string]$Kind='SETUP') {
    Write-Host "`n$Kind   /   FINAL MODEL CHECK" -ForegroundColor Cyan
    Write-Host 'Model            Usable here    Runtime' -ForegroundColor DarkCyan
    foreach ($row in Get-AvailabilityRows $State) {
        $color=switch($row.Usable){'YES'{'Green'} 'NO'{'Yellow'} default {'Gray'}}
        Write-Host ('{0,-17}{1,-15}{2}' -f $row.Model,$row.Usable,$row.Runtime) -ForegroundColor $color
        Write-Host "  $($row.Evidence)"
        if ($row.Model -eq 'Phi Silica') { Write-Host "  Windows API: $script:apiState" }
    }
    if ($script:windowsAfter) {
        Write-Host "AI settings page: $($script:windowsAfter.SettingsVisible)   /   CoreAI: $($script:windowsAfter.Core)   /   Restart pending: $($script:windowsAfter.Restart)"
    }
    foreach ($toolName in 'PowerToys','AIDevGallery','FoundryLocal','Copilot','FoundryJS') {
        if ($State.Contains($toolName)) {Write-Host "Optional helper / $toolName installation: $($State[$toolName])"}
    }
    if ($State.Contains('Media')) { Write-Host "Optional media: $($State['Media'])" }
    $ok=@(Get-AvailabilityRows $State | Where-Object Usable -eq 'YES').Count
    $total=@(Get-AvailabilityRows $State | Where-Object Usable -ne 'NOT TESTED').Count
    if ($total) {Write-Host "$ok/$total selected text models answered. Windows AI, Windows ML and Microsoft preview are separate interfaces." -ForegroundColor Cyan}
    if ($State['Phi Silica'] -like 'Failed*') {
        Write-Host 'Phi Silica: no equivalent system runtime was verified. For local text, use a working Phi-3 or Aion row above.' -ForegroundColor Yellow
    }
    Write-Host 'NO means unavailable in this run. A failed download or missing runtime does not prove incompatible hardware.'
    $failures = @($State.Keys | Where-Object {
        $key = $_
        if ($State[$key] -like 'Failed*') {
            $prefix = if ($key -like 'Phi-4 Mini / *') {'Phi-4 Mini / '} else {''}
            $recovered = ($key -eq ($prefix+'WinML DirectML') -and $State[($prefix+'WinML CPU')] -eq 'Passed') -or
                ($key -eq 'Aion Preview' -and $State['Aion WebGPU'] -eq 'Passed')
            if ($recovered) {Write-Warning "$key failed. An alternative backend answered."}
            !$recovered
        }
    })
    if (@(Get-AvailabilityRows $State | Where-Object Usable -eq 'NO').Count -or $failures.Count) { $script:exitCode=1 }
}
function Invoke-WindowsNativeProbe([switch]$Prepare) {
    if (!(Test-Registered)) { throw 'The Windows AI test bridge is missing. Run Setup for Phi Silica first.' }
    $alias=Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\PhiSilicaRTXApp.exe'
    if (!(Test-Path -LiteralPath $alias)) { throw 'Enable the Phi Silica test alias under Settings > Apps > Advanced app settings.' }
    $id=[guid]::NewGuid().ToString('N')
    $job=Join-Path $workspace "$id-job.json"
    $reply=Join-Path $workspace "$id-reply.json"
    $mode=if ($Prepare){'prepare'}else{'generate'}
    @{Mode=$mode;Prompt='Reply with the number 7 only.'}|ConvertTo-Json -Compress| Set-Content -LiteralPath $job -Encoding utf8NoBOM
    $failure=$null
    try { Invoke-LocalProcess $alias @('--model-request',$job,$reply) -Timeout $(if($Prepare){1140}else{320}) }
    catch { $failure=$_.Exception.Message }
    if (!(Test-Path -LiteralPath $reply)) { throw "Windows did not return a probe report. $failure" }
    $data=Get-Content -LiteralPath $reply -Raw|ConvertFrom-Json
    try { $evidence=Get-ActivationEvidence $data } catch {
        if ($failure) { throw "$($_.Exception.Message) $failure" }
        throw
    }
    if ($failure) { throw $failure }
    Write-Host $evidence -ForegroundColor Green
    foreach ($file in $job,$reply) { if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file -Force } }
}
function Test-LocalAI {
    $summary=[ordered]@{}
    $script:phiQuality=$null
    $script:miniFourQuality=$null
    $script:apiState='No Windows API result'
    $script:windowsAfter=$null
    try { $script:windowsAfter=Get-AIInventory } catch { Write-Warning $_.Exception.Message }
    Invoke-JobStep 'Phi Silica' { Invoke-WindowsNativeProbe }
    Test-PhiMini
    if (Test-Path -LiteralPath "$cache/phi4-mini-winml/model/model.onnx.data") {Test-PhiMini -Phi4}
    Invoke-JobStep 'Aion Preview' {
        Assert-DirectGpu
        $exe=Join-Path $cache 'native-client/AionSmoke.exe'
        if (!(Test-Path -LiteralPath $exe)) { throw 'Preview client not installed. Check the Aion preview terms in Setup.' }
        $reply=Join-Path $workspace ([guid]::NewGuid().ToString('N')+'.json')
        Invoke-LocalProcess $exe @($reply) -Timeout 260
        $answer=Get-Content -Raw -LiteralPath $reply|ConvertFrom-Json
        if (!$answer.passed -or !$answer.answer) {
            if ($answer.detail -match 'EngineErrorEpDeviceUnavailable') {throw 'Aion preview execution provider unavailable on this device.'}
            throw "Aion Preview returned no generated answer. $($answer.detail)"
        }
        if ($answer.answer -notmatch '\bParis\b') { Write-Warning 'Aion Preview generated text but missed the reference answer (Paris).' }
    }
    if ($summary['Aion Preview'] -ne 'Passed') {
        Invoke-JobStep 'Aion WebGPU' {
            Assert-DirectGpu
            $web=Join-Path $cache 'aion-webgpu'
            $python=Join-Path $web 'venv314/Scripts/python.exe'
            if (!(Test-Path -LiteralPath $python)) {throw 'WebGPU runner is missing. Choose Aion in setup.'}
            $reply=Join-Path $workspace ([guid]::NewGuid().ToString('N')+'.json')
            Invoke-LocalProcess $python @('-P','-s','-B','-X','utf8',"$workspace/tools/AionWebGpu.py","$web/model",$reply) -Timeout 240
            $answer=Get-Content -Raw -LiteralPath $reply | ConvertFrom-Json
            if (!$answer.passed -or !$answer.answer) { throw "Aion WebGPU failed: $($answer.detail)" }
        }
    }
    Show-Availability $summary 'VERIFY'
}


function New-TextTestJob([string]$Engine,[string]$Question) {
    $shell=[powershell]::Create()
    $shell.AddScript({
        param($Engine,$Question,$Config,$Functions)
        $ErrorActionPreference='Stop'
        foreach ($name in $Config.Keys) { Set-Variable -Name $name -Value $Config[$name] }
        foreach ($name in $Functions.Keys) {
            Set-Item -Path ("function:"+$name) -Value ([scriptblock]::Create($Functions[$name]))
        }
        $script:answerEngine=$null
        $data=switch ($Engine) {
            Windows { Use-Native 'generate' $Question }
            Phi3 { Start-PhiText $Question }
            Phi4 { Start-PhiText $Question -Phi4 }
            NeuralSplice { Invoke-NeuralSplice $Question }
            Aion { Start-AionText $Question }
            default { throw 'Select exactly one model.' }
        }
        $response=@($data | Where-Object { $_ -is [string] -and ![string]::IsNullOrWhiteSpace($_) }) | Select-Object -Last 1
        if (!$response -or !$script:answerEngine) { throw 'Generation returned no attributable response.' }
        [pscustomobject]@{Engine=$script:answerEngine;Text=$response}
    }.ToString()) | Out-Null
    $defs=@{}
    foreach ($f in 'Assert-DirectGpu','Get-PhiGpuEvidence','Initialize-PhiAdapter','Use-Native','Test-Registered','Invoke-LocalProcess','Invoke-NeuralSplice','Invoke-PhiWinML','Start-PhiText','Start-AionText') {
        $defs[$f]=(Get-Command $f -CommandType Function).Definition
    }
    $settings=@{appName=$appName;cache=$cache;workspace=$workspace}
    [void]$shell.AddArgument($Engine).AddArgument($Question).AddArgument($settings).AddArgument($defs)
    try { [pscustomobject]@{Worker=$shell;Handle=$shell.BeginInvoke();Watch=[Diagnostics.Stopwatch]::StartNew()} }
    catch { $shell.Dispose();throw }
}
function New-TestWindow([string]$Selected) {
    Add-Type -AssemblyName PresentationFramework
    [xml]$layout=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="Windows AI Setup | Model test" Width="790" Height="602" MinWidth="675" MinHeight="525"
    Background="#0D1721" Foreground="#EAF2F8" FontFamily="Segoe UI" WindowStartupLocation="CenterScreen">
    <Window.Resources>
        <Style TargetType="Button">
            <Setter Property="Background" Value="#223447"/><Setter Property="Foreground" Value="#DEEBF8"/>
            <Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="17,9"/>
            <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
                <Border Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}">
                    <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <ControlTemplate.Triggers>
                    <Trigger Property="IsMouseOver" Value="True"><Setter Property="Opacity" Value=".83"/></Trigger>
                    <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value=".58"/></Trigger>
                </ControlTemplate.Triggers>
            </ControlTemplate></Setter.Value></Setter>
        </Style>
        <Style TargetType="TextBox">
            <Setter Property="Padding" Value="12,10"/><Setter Property="TextWrapping" Value="Wrap"/>
            <Setter Property="VerticalScrollBarVisibility" Value="Auto"/><Setter Property="AcceptsReturn" Value="True"/>
            <Setter Property="Background" Value="#142535"/><Setter Property="Foreground" Value="#EFF8FF"/>
            <Setter Property="BorderBrush" Value="#2C4558"/><Setter Property="FontSize" Value="16"/>
            <Setter Property="CaretBrush" Value="#62E6C7"/><Setter Property="FontFamily" Value="Segoe UI"/>
        </Style>
    </Window.Resources>
    <Grid Margin="28,22">
        <Grid.RowDefinitions>
            <RowDefinition Height="39"/><RowDefinition Height="56"/><RowDefinition Height="34"/>
            <RowDefinition Height="93"/><RowDefinition Height="61"/><RowDefinition Height="*"/><RowDefinition Height="34"/>
        </Grid.RowDefinitions>
        <TextBlock Text="Test a local model" FontSize="26" FontWeight="SemiBold"/>
        <TextBlock Text="WINDOWS AI    /    VERIFICATION" HorizontalAlignment="Right" VerticalAlignment="Center" Foreground="#71DFCA" FontSize="12" FontWeight="Bold"/>
        <UniformGrid Grid.Row="1" Rows="1" Columns="4" Margin="0,9,0,7">
            <Button Name="Windows" Content="Phi Silica" Margin="0,0,6,0"/>
            <Button Name="Phi3" Content="Phi-3 Mini" Margin="3,0,3,0"/>
            <Button Name="Phi4" Content="Phi-4 Mini" Margin="3,0,3,0"/>
            <Button Name="Aion" Content="Aion" Margin="6,0,0,0"/>
        </UniformGrid>
        <TextBlock Name="Runtime" Grid.Row="2" FontSize="14" VerticalAlignment="Center" Foreground="#AFCBDE"/>
        <TextBox Name="Question" Grid.Row="3" Text="What is 12 multiplied by 7? Reply with the number only."/>
        <TextBlock Grid.Row="4" Text="Test response" VerticalAlignment="Center" FontWeight="SemiBold" FontSize="16"/>
        <StackPanel Grid.Row="4" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
            <Button Name="Clear" Content="Clear" Margin="0,0,9,0"/>
            <Button Name="Run" Content="Run test" Background="#6FE2C5" Foreground="#052626" MinWidth="118"/>
        </StackPanel>
        <TextBox Grid.Row="5" Name="Answer" IsReadOnly="True"/>
        <TextBlock Grid.Row="6" Name="State" Text="Ready for a local test. No setup or downloads are started here." Foreground="#AFCBDE" VerticalAlignment="Bottom" FontSize="13" TextTrimming="CharacterEllipsis"/>
    </Grid>
</Window>
'@
    $reader=[Xml.XmlNodeReader]::new($layout)
    try { $window=[Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Close() }
    $controls=@{}
    foreach ($key in 'Windows','Phi3','Phi4','Aion','Runtime','Question','Run','Answer','Clear','State') { $controls[$key]=$window.FindName($key) }
    $state=@{Engine=$null;Job=$null;Closing=$false}
    $backends=@{Windows='Phi Silica   /   Windows AI API';Phi3="Phi-3 Mini   /   Windows ML DirectML or CPU";Phi4='Phi-4 Mini   /   Windows ML DirectML or CPU';Aion='Aion   /   Microsoft preview first   /   WebGPU fallback'}
    $choose={
        param($Which)
        $state.Engine=$Which
        foreach ($name in $backends.Keys) {
            $controls[$name].Background=if ($Which -eq $name) {'#6FE2C5'}else{'#223447'}
            $controls[$name].Foreground=if ($Which -eq $name) {'#052626'}else{'#DEEBF8'}
        }
        $controls.Runtime.Text=$backends[$Which]
        $controls.Answer.Clear()
        $controls.State.Text='Ready for a local test. No setup or downloads are started here.'
    }.GetNewClosure()
    foreach ($key in $backends.Keys) { $controls[$key].Add_Click({param($sender,$eventArgs) & $choose $sender.Name}.GetNewClosure()) }
    & $choose $(if ($Selected -eq 'Auto'){'Windows'}else{$Selected})
    $timer=[Windows.Threading.DispatcherTimer]::new()
    $timer.Interval=[TimeSpan]::FromMilliseconds(180)
    $runner=${function:New-TextTestJob}
    $launch={
        if ($state.Job) { return }
        if ([string]::IsNullOrWhiteSpace($controls.Question.Text)) { $controls.State.Text='Enter a prompt.';return }
        $controls.Answer.Clear()
        try {
            $state.Job=& $runner $state.Engine $controls.Question.Text
            foreach ($x in 'Run','Clear','Phi3','Phi4','Aion','Windows','Question') { $controls[$x].IsEnabled=$false }
            $controls.State.Text='Waiting for the selected runtime...'
            $timer.Start()
        } catch { $controls.Answer.Text=$_.Exception.Message;$controls.State.Text='Test failed. Run Setup for this model.' }
    }.GetNewClosure()
    $controls.Run.Add_Click($launch)
    $controls.Clear.Add_Click({$controls.Question.Clear();$controls.Answer.Clear();$controls.State.Text='Ready';$null=$controls.Question.Focus()}.GetNewClosure())
    $timer.Add_Tick({
        $running=$state.Job
        if (!$running) { return }
        $elapsed=$running.Watch.Elapsed.TotalSeconds
        if (!$running.Handle.IsCompleted) {
            $controls.State.Text=('Waiting for {0}   /   {1:N0} s' -f $state.Engine,$elapsed)
            return
        }
        $timer.Stop()
        try {
            $result=$running.Worker.EndInvoke($running.Handle) | Select-Object -Last 1
            if (!$result.Text) { throw 'No response.' }
            $controls.Answer.Text=$result.Text
            $controls.State.Text=('{0}   /   Answer received in {1:N1} s' -f $result.Engine,$elapsed)
        } catch {
            $controls.State.Text='Test failed. Run Setup for this model.'
            $controls.Answer.Text=$_.Exception.GetBaseException().Message
        } finally {
            $running.Worker.Dispose();$state.Job=$null
            foreach ($x in 'Run','Clear','Phi3','Phi4','Aion','Windows','Question') { $controls[$x].IsEnabled=$true }
            if ($state.Closing) { $window.Close() }
        }
    }.GetNewClosure())
    $window.Add_Closing({
        param($sender,$eventArgs)
        if ($state.Job) { $eventArgs.Cancel=$true;$state.Closing=$true;$controls.State.Text='Closing after this local request finishes.' }
    }.GetNewClosure())
    $window
}
function Open-TestWindow {
    if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { throw 'Launch PowerShell with -STA for the optional test window.' }
    $window=New-TestWindow $Backend
    [void]$window.ShowDialog()
}


function Confirm-AionSetup {
    Write-Host 'Aion preview | Limited to Windows app development and testing. Review the Microsoft terms before continuing.' -ForegroundColor Yellow
    Write-Host 'EULA: https://github.com/microsoft/Aion-Instruct-Preview-Sample/blob/main/docs/Aion-Instruct-Preview-Pre-Release-EULA.docx'
    Write-Host 'ONNX alternative: https://huggingface.co/microsoft/Aion-1.0-Instruct-2.3B-ONNX-WebGPU'
    if ($AcceptAionLicense) {
        Approve 'Continue with the selected components including the Aion preview?'
        return $true
    }
    if ($Yes) { Write-Host 'Unattended preview requires -AcceptAionLicense. Using WebGPU instead.'; return $false }
    Write-Host 'Y = accept the Microsoft Aion preview license and start setup.'
    Write-Host 'S = skip the preview and use WebGPU for Aion. N = cancel the whole setup.'
    $choice=Read-Host 'Confirm setup and accept the preview license? [y/s/N]'
    if ($choice -in @('y','yes','ja','j')) { return $true }
    if ($choice -in @('s','skip')) { return $false }
    throw 'Setup cancelled before installation.'
}
function Start-Setup {
    if (!(Test-Path -LiteralPath $cache)) { [void][IO.Directory]::CreateDirectory($cache) }
    $script:apiState='Not tested'
    $script:windowsAfter=$null
    $free=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($cache)).AvailableFreeSpace
    Write-Host ("Local free space: {0:N1} GiB" -f ($free/1GB))
    if ($free -lt 1GB) { throw 'Less than 1 GiB available. Free some disk space before setup.' }
    $summary=[ordered]@{}
    $script:phiQuality=$null
    if ([Environment]::OSVersion.Version.Build -lt 26100) {
        Write-Host 'Windows AI verification requires Windows 11 build 26100+. Recommended: stable Windows Update. Other models can still be attempted.'
    }
    Show-Plan
    Write-Host "Selected: $($Models -join ', '). Downloads may require several GB per model."
    Write-Host 'Selected features can install software via winget, NuGet and PyPI, download weights, register an app for your account and start a local model service. Review third-party terms before accepting.'
    Write-Host 'STEP 1/3    Inspect Windows and review required changes' -ForegroundColor Cyan
    $inspection=$null
    if ('AIDevGallery' -in $Models -or 'Copilot' -in $Models) {Write-Host 'Selected Store apps use Microsoft Store source terms. Confirm installation if prompted. Copilot can use cloud services.'}
    if ('PhiSilica' -in $Models) {
        try {
            $inspection=Get-AIInventory
            Show-WindowsAI $inspection
            Get-WindowsModelState
            Write-Host "Before setup: $script:apiState"
        } catch { $script:repairNote='Inventory incomplete; repair phase may have been skipped.'; Write-Warning "Inventory incomplete: $($_.Exception.Message)" }
        Write-Host 'Windows will be asked to prepare Phi Silica if available. This can download several GB. Setup can re-register staged Microsoft AI components and start the AI service. Separate prompts cover privacy, updates and optional Store apps.'
    }
    $script:acceptedPreview=$false
    if ('Aion' -in $Models) {
        $script:acceptedPreview=Confirm-AionSetup
    } else { Approve 'Continue with the selected components?' }
    Initialize-SetupTools -Selected $Models
    Write-Host 'STEP 2/3    Restore components and prepare selected runtimes' -ForegroundColor Cyan
    if ('PhiSilica' -in $Models) {
        if ($inspection) {
            try { Start-RepairPhase $inspection }
            catch { $script:repairNote='Repair phase failed or was skipped; see warning above.'; Write-Warning "Windows configuration step: $($_.Exception.Message)" }
        }
        Invoke-JobStep 'Phi Silica' { Setup-Native }
        try { $script:windowsAfter=Get-AIInventory } catch { Write-Warning 'Windows status refresh was unavailable.' }
    }
    if ('Phi3' -in $Models) {
        Test-PhiMini -Setup
    }
    if ('Phi4' -in $Models) { Test-PhiMini -Setup -Phi4 }
    if ('Aion' -in $Models) {
        if ($script:acceptedPreview) {
            Invoke-JobStep 'Aion Preview' { Invoke-Aion 1 }
        } else { $summary['Aion Preview']='Skipped: terms not accepted' }
        if ($summary['Aion Preview'] -ne 'Passed') {
            Invoke-JobStep 'Aion WebGPU' { Invoke-AionWebGpu }
        }
    }
    foreach ($optional in 'PowerToys','AIDevGallery','FoundryLocal','Copilot','FoundryJS') {
        if ($optional -notin $Models) {continue}
        if ($optional -in 'AIDevGallery','Copilot' -and (Get-AIInventory).Managed) {
            $summary[$optional]='Skipped: managed device. Ask your administrator.'
            continue
        }
        $title=$optional
        Invoke-JobStep $title {Install-OptionalTool $optional}
    }
    if ('Media' -in $Models) {
        Invoke-JobStep 'Media' { Install-Media }
    }
    Write-Host 'STEP 3/3    Check the setup outcome' -ForegroundColor DarkCyan
    if ($summary['Phi Silica'] -like 'Failed*') {
        $build=[Environment]::OSVersion.Version.Build
        Write-Host 'GPU preview: check Developer Mode, the manufacturer driver and Windows build 26300.8553+ on Experimental. See menu 8 for requirements.'
    Write-Host "Recommended channel: $(Get-ChannelAdvice $build)" -ForegroundColor Cyan
        if ($build -lt 26100) {
            Write-Host 'Install the stable Windows 11 feature update first. You can continue with the local alternatives.'
            if (!$Yes -and (Read-Host 'Open Windows Update now? [y/N]') -eq 'y') { Start-Process 'ms-settings:windowsupdate' }
        } else {
            Write-Host 'Check Windows AI component availability, GPU drivers, free disk space and registration permissions. Restart after pending updates.'
        }
    }
    Show-Availability $summary
}

function Restore-WindowsAIState {
    $backupPath=Join-Path $root 'backups'
    $snapshots=@(Get-ChildItem -LiteralPath $backupPath -File -Filter 'windows-ai-*.json' -ErrorAction SilentlyContinue |
        Where-Object { !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | Sort-Object LastWriteTime -Descending)
    if ($SnapshotName) { $snapshot=$snapshots | Where-Object Name -CEQ $SnapshotName | Select-Object -First 1 }
    else { $snapshot=$snapshots | Select-Object -First 1 }
    if (!$snapshot) { throw 'No matching Windows AI settings snapshot found.' }
    $state=Get-Content -LiteralPath $snapshot.FullName -Raw | ConvertFrom-Json
    $now=Get-AIInventory
    Write-Host "Backup: $($snapshot.Name) / $RestoreGroup"
    foreach ($name in $state.Services.PSObject.Properties.Name) {
        if ($name -notin $now.Services.Keys) {throw 'Unknown service in snapshot'}
        if ($RestoreGroup -in 'All','Services' -and $now.Services[$name] -ne $state.Services.$name) {
            Write-Host "$name · $($now.Services[$name]) -> $($state.Services.$name) · Administrator"
        }
    }
    if ($RestoreGroup -in 'All','Filters') {
        foreach ($key in 'HKLM','HKCU') {Write-Host "$key · $($now.Filters[$key]) -> $($state.Filters.$key)"}
    }
    if ($RestoreGroup -in 'All','Privacy') {
        $known=@(Get-TextImagePrivacy)
        foreach ($row in @($state.Privacy)) {
            $entry=$known | Where-Object {$_.Path -ceq $row.Path -and $_.Name -ceq $row.Name -and $_.Scope -ceq $row.Scope}
            if (!$entry) {throw 'Unknown privacy setting in snapshot'}
            Write-Host "$($row.Scope) $($row.Category) · $($entry.Value) -> $($row.Value)"
        }
    }
    if ($PreviewOnly) {return}
    if (!$Yes -and (Read-Host 'Type RESTORE to apply the snapshot') -cne 'RESTORE') { $script:exitCode=1; Write-Warning 'Restore declined.'; return }
    $admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $skipped=@()
    Save-WindowsAIState $now
    foreach ($name in $state.Services.PSObject.Properties.Name) {
        if ($RestoreGroup -notin 'All','Services') {continue}
        $recorded=[string]$state.Services.$name
        $startType=if ($recorded -eq 'Disabled') {'Disabled'} elseif ($recorded -match '/ (Automatic|Manual|Disabled)$') {$Matches[1]} else {$null}
        if (!$startType -or $recorded -eq 'Missing') { continue }
        if (!$admin) { $skipped+="service $name (needs administrator)"; continue }
        try {
            if ((Get-Service -Name $name -ErrorAction Stop).StartType -ne $startType) {
                Set-Service -Name $name -StartupType $startType -ErrorAction Stop
                Write-Host "Restored service start type: $name = $startType"
            }
        } catch { $skipped+="service $name : $($_.Exception.Message)" }
    }
    foreach ($scope in 'HKLM','HKCU') {
        $path=$scope+':\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        if ($RestoreGroup -notin 'All','Filters') {continue}
        $recorded=$state.Filters.$scope
        if ($scope -eq 'HKLM' -and !$admin) { if ($recorded) { $skipped+='HKLM settings page filter (needs administrator)' }; continue }
        try {
            if ($recorded) { [void](New-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -Value $recorded -PropertyType String -Force -ErrorAction Stop) }
            elseif ((Get-Item -LiteralPath $path -ErrorAction SilentlyContinue).GetValueNames() -contains 'SettingsPageVisibility') {
                Remove-ItemProperty -LiteralPath $path -Name SettingsPageVisibility -ErrorAction Stop
            }
            Write-Host "Restored AI settings page filter ($scope)."
        } catch { $skipped+="settings page filter $scope : $($_.Exception.Message)" }
    }
    foreach ($row in @($state.Privacy)) {
        if ($RestoreGroup -notin 'All','Privacy') {continue}
        if ($row.Scope -eq 'HKLM' -and !$admin) { $skipped+="consent $($row.Category) HKLM (needs administrator)"; continue }
        try {
            if ($row.Present) {
                [void](New-ItemProperty -LiteralPath $row.Path -Name $row.Name -Value $row.Value -PropertyType $row.Kind -Force -ErrorAction Stop)
            } elseif ((Get-Item -LiteralPath $row.Path -ErrorAction SilentlyContinue).GetValueNames() -contains $row.Name) {
                Remove-ItemProperty -LiteralPath $row.Path -Name $row.Name -ErrorAction Stop
            }
            Write-Host "Restored consent value: $($row.Scope) $($row.Category)"
        } catch { $skipped+="consent $($row.Category) : $($_.Exception.Message)" }
    }
    if ($skipped.Count) { $script:exitCode=1; Write-Warning "Not restored: $($skipped -join '; ')" }
    else { Write-Host 'Snapshot restored.' -ForegroundColor Green }
    $after=Get-AIInventory
    Write-Host "Verification · AI settings: $($after.SettingsVisible)"
    if ($RestoreGroup -in 'All','Services') {
        foreach ($name in $state.Services.PSObject.Properties.Name) {
            Write-Host "$name · $($now.Services[$name]) -> $($after.Services[$name])"
        }
    }
}

function Start-Assistant {
    switch ($Action) {
        Plan { Show-Plan; return }
        RestoreApps {
            if ((Get-AIInventory).Managed) {throw 'Ask the administrator to restore these Store apps.'}
            Restore-AIStoreApps -Names @((Get-AIStoreApps).Keys)
            if ($script:storeFailures.Count) {throw "Store registration unconfirmed: $($script:storeFailures -join ', ')."}
            if ($script:storeDeclined.Count) { $script:exitCode=1; Write-Warning "Declined, not restored: $($script:storeDeclined -join ', ')." }
            return
        }
        Check { Invoke-PhiCheck; return }
        Settings { Show-WindowsSettings;return }
        Verify { Test-LocalAI;return }
        RestoreSnapshot { Restore-WindowsAIState;return }
        Test { Open-TestWindow;return }
        Upgrade {
            Show-Plan
            Write-Host 'Install available stable feature updates first, restart if requested, then retry Setup.'
            if ((Read-Host 'Open Windows Update? [Y/n]') -in @('','Y','Yes')) { Start-Process 'ms-settings:windowsupdate' }
            if ((Read-Host 'Show optional preview channel instructions? [y/N]') -in @('y','yes')) { Start-ChannelHelper }
        }
        Channels { Start-ChannelHelper }
        Apps { Start-Process 'ms-settings:appsfeatures' }
        Prereqs {Initialize-SetupTools;return}
        Setup { Start-Setup }
        Full { $script:Models=@('PhiSilica','Phi3','Aion','Media');Start-Setup }
        Open { if ($Backend -in 'Aion','Phi3','Phi4' ) { Open-TestWindow } else { Open-Native } }
        Text {
            if (!$Prompt) { throw 'A prompt is required.' }
            if ($Operation -eq 'structured' -and !$Schema) { throw 'JSON schema required.' }
            if ($Operation -eq 'context' -and !$FollowUp) { throw 'Follow-up required.' }
            Use-Native $Operation $Prompt $Schema $FollowUp
            return
        }
        Ask {
            if (!$Prompt) { $Prompt=Read-Host 'Question' }
            if ($Backend -eq 'Windows') { Use-Native 'generate' $Prompt;return }
            if ($Backend -eq 'Aion') { Start-AionText $Prompt;return }
            if ($Backend -eq 'Phi3') { $answer=Start-PhiText $Prompt; Write-Host $script:answerEngine -ForegroundColor Green; $answer; return }
            if ($Backend -eq 'Phi4') { $answer=Start-PhiText $Prompt -Phi4; Write-Host $script:answerEngine -ForegroundColor Green; $answer; return }
            if ($Backend -eq 'NeuralSplice') { Invoke-NeuralSplice $Prompt;return }
            if (Test-Registered) {
                try { Use-Native 'generate' $Prompt;return } catch { Write-Warning $_.Exception.Message }
            }
            try { Start-AionText $Prompt;return } catch { Write-Warning $_.Exception.Message }
            if (Test-Path -LiteralPath "$cache/phi4-mini-winml/model/model.onnx.data") {
                try { Start-PhiText $Prompt -Phi4;return } catch { Write-Warning $_.Exception.Message }
            }
            Start-PhiText $Prompt
        }
        OCR {
            if (!$InputFile) { $InputFile=Read-Host 'Local image' }
            $img=Get-Item -LiteralPath $InputFile
            if ($img.PSIsContainer -or $img.FullName -notmatch '^[A-Za-z]:[\\/]') { throw 'Choose a local image.' }
            Use-Native 'ocr' $img.FullName
        }
        Media {
            $params=@{InputFile=$InputFile;OutputFile=$OutputFile;Mask=$Mask;Language=$Language}
            if ($Tool) { $params.Action=$Tool }
            & "$workspace/Media.ps1" @params
        }
    }
}
function Get-WinMLPackages {
    $matchesByName=@{}
    foreach ($p in @(Get-AppxPackage -Name '*WinML*' -PackageTypeFilter Main,Framework,Optional -ErrorAction Stop)) {
        if ($p.IsResourcePackage -or $p.Status -ne 'Ok' -or $p.PublisherId -ne '8wekyb3d8bbwe') {continue}
        if ($p.Name -match '^Microsoft\.WinML\.(NVIDIA\.TRT-RTX|Intel\.OpenVINO|ONNX\.WebGPU)\.EP\.\d+$') {
            $matchesByName[$Matches[1]]=$p.Version
        }
    }
    return $matchesByName
}
function Initialize-WinMLProviders {
    if ($script:providersChecked) {return}
    $stamp=Join-Path $cache 'winml-providers-checked.txt'
    if ((Test-Path -LiteralPath $stamp) -and (Get-Item -LiteralPath $stamp).LastWriteTime -gt (Get-Date).AddHours(-24)) {
        $script:providersChecked=$true; return
    }
    if ([Environment]::OSVersion.Version.Build -lt 26100) {Write-Warning 'Windows ML needs a compatible Windows 11 build.';return}
    $inventory=Get-WinMLPackages
    $missing=@('NVIDIA.TRT-RTX','Intel.OpenVINO','ONNX.WebGPU'|Where-Object {!$inventory.ContainsKey($_)})
    if ($missing.Count) {
        Write-Host "Not registered: $($missing -join ', '). Windows ML will determine compatibility."
        Approve 'Prepare the supported Windows ML providers? Windows may download runtime packages.'
    }
    $dotnet=Find-Executable @("$env:ProgramFiles\dotnet\dotnet.exe",'dotnet.exe')
    if (!$dotnet) {throw 'Windows ML provider preparation requires .NET 10.'}
    $out=Join-Path $workspace 'provider-client'
    Invoke-LocalProcess $dotnet @('build',"$workspace/tools/Providers/Providers.csproj",'-c','Release','--nologo','--configfile',"$workspace/src/NuGet.Config",'-o',$out) -Timeout 360
    Invoke-LocalProcess "$out/Providers.exe" @() -Timeout 600
    [void][IO.Directory]::CreateDirectory($cache)
    Set-Content -LiteralPath $stamp -Value (Get-Date -Format o) -Encoding ascii
    $script:providersChecked=$true
}
function Get-NodeTools {
    $node=Find-Executable @("$env:ProgramFiles\nodejs\node.exe",'node.exe')
    if (!$node) {return}
    $cli=Join-Path (Split-Path $node) 'node_modules/npm/bin/npm-cli.js'
    if (!(Test-Path -LiteralPath $cli -PathType Leaf)) {return}
    $v=& $node -p 'process.versions.node'
    if ($LASTEXITCODE -or [version]$v -lt [version]'22.19.0') {return}
    [pscustomobject]@{Node=$node;Cli=$cli}
}
function Get-FoundryProject {
    Join-Path $root 'foundry-js/2.5.0-7.82.1'
}
function Test-FoundryProject {
    $dir=Get-FoundryProject
    $tools=Get-NodeTools
    if (!$tools -or !(Test-Path -LiteralPath "$dir/health.mjs")) {return $false}
    if ($workspace -and (Test-Path -LiteralPath "$workspace/tools/FoundryJs/health.mjs") -and (Get-FileHash "$dir/health.mjs").Hash -ne (Get-FileHash "$workspace/tools/FoundryJs/health.mjs").Hash) {return $false}
    try {Invoke-LocalProcess $tools.Node @("$dir/health.mjs") -Timeout 60;return $true}
    catch {return $false}
}
function Install-FoundryProject {
    if (Test-FoundryProject) {Write-Host 'Local SDK and OpenAI client verified.';return}
    $tools=Get-NodeTools
    if (!$tools) {throw 'Node.js 22.19+ with npm is required.'}
    $dir=Get-FoundryProject
    $src=Join-Path $workspace 'tools/FoundryJs'
    [void][IO.Directory]::CreateDirectory($dir)
    foreach ($file in 'package.json','package-lock.json') {
        $dst=Join-Path $dir $file
        if ((Test-Path $dst) -and [IO.File]::ReadAllText($dst).Trim().Replace("`r`n","`n") -cne [IO.File]::ReadAllText("$src/$file").Trim().Replace("`r`n","`n")) {
            throw 'Local package definition changed. Keep your copy and move the project aside before retrying.'
        }
        if (!(Test-Path $dst)) {Copy-Item -LiteralPath "$src/$file" -Destination $dst}
    }
    $setup=Join-Path $dir 'node_modules/foundry-local-sdk/script/install-native.cjs'
    if (Test-Path "$dir/node_modules") {
        Copy-Item -LiteralPath "$src/health.mjs" -Destination $dir -Force
        if (Test-FoundryProject) {Write-Host "Verified existing npm project: $dir";return}
        $aside=Join-Path $dir ('node_modules.incomplete-'+(Get-Date -Format yyyyMMddHHmmss))
        Move-Item -LiteralPath "$dir/node_modules" -Destination $aside
        Write-Warning "Incomplete SDK folder moved aside to $aside. Reinstalling."
    }
    Invoke-LocalProcess $tools.Node @('--use-system-ca',$tools.Cli,'ci','--prefix',$dir,'--strict-ssl','--ignore-scripts','--no-fund','--no-audit','--registry=https://registry.npmjs.org') -Timeout 600
    $previousFeeds=$env:FOUNDRY_LOCAL_NUGET_FEEDS
    try {
        $env:FOUNDRY_LOCAL_NUGET_FEEDS='https://api.nuget.org/v3/index.json'
        Invoke-LocalProcess $tools.Node @('--use-system-ca',$setup) -Timeout 900
    } finally { $env:FOUNDRY_LOCAL_NUGET_FEEDS=$previousFeeds }
    foreach ($dll in 'onnxruntime.dll','onnxruntime-genai.dll') {
        $path=Join-Path $dir "node_modules/foundry-local-sdk/prebuilds/win32-x64/$dll"
        if (!(Test-Path -LiteralPath $path)) { throw "Foundry native library missing after install: $dll" }
        $signature=Get-AuthenticodeSignature -LiteralPath $path
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Microsoft Corporation') {
            throw "Foundry native library signature check failed: $dll"
        }
    }
    Copy-Item -LiteralPath "$src/health.mjs" -Destination $dir -Force
    if (!(Test-FoundryProject)) {throw 'Native Foundry SDK or OpenAI client failed the local test.'}
    Write-Host "Local npm project: $dir"
}

function Get-SetupNeeds([string[]]$Selected=@()) {
    $all=!$Selected.Count
    $needsNode=$all -or 'FoundryJS' -in $Selected -or 'AIDevGallery' -in $Selected
    $needsDotNet=$all -or @($Selected | Where-Object { $_ -in 'PhiSilica','Phi3','Phi4','Aion','Media','FoundryLocal' }).Count
    $needsPython=$all -or 'Media' -in $Selected -or 'Aion' -in $Selected
    $needsWebView=$all -or @($Selected | Where-Object { $_ -in 'Copilot','AIDevGallery','PowerToys','FoundryJS' }).Count
    if ($needsNode -and !(Get-NodeTools)) {'OpenJS.NodeJS.LTS'}
    if (!(Find-Executable @('winget.exe',"$env:LOCALAPPDATA\Microsoft\WindowsApps\winget.exe"))) {'Microsoft.AppInstaller'}
    $webview=@("${env:ProgramFiles(x86)}\Microsoft\EdgeWebView\Application","$env:ProgramFiles\Microsoft\EdgeWebView\Application","$env:LOCALAPPDATA\Microsoft\EdgeWebView\Application")
    if ($needsWebView -and !($webview | Where-Object { Test-Path -Path "$_\*\msedgewebview2.exe" -PathType Leaf })) {'Microsoft.EdgeWebView2Runtime'}
    $vc=Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64' -ErrorAction SilentlyContinue
    if ($needsDotNet -and ($vc.Installed -ne 1 -or ([version]($vc.Version -replace '^v','')) -lt [version]'14.38.0.0')) {'Microsoft.VCRedist.2015+.x64'}
    $dotnet=Find-Executable @("$env:ProgramFiles\dotnet\dotnet.exe",'dotnet.exe')
    if ($needsDotNet -and (!$dotnet -or !(@(& $dotnet --list-sdks) -match '^10\.'))) {'Microsoft.DotNet.SDK.10'}
    $py=Find-Executable @('py.exe',"$env:LOCALAPPDATA/Programs/Python/Launcher/py.exe","$env:SystemRoot/py.exe")
    if ($needsPython -and $py) { & $py -3.14 -I -c 'import venv,ssl,sys;sys.exit(sys.version_info[:3]!=(3,14,11) or sys.maxsize<=2**32 or not sys._is_gil_enabled())' 2>$null }
    if ($needsPython -and (!$py -or $LASTEXITCODE -ne 0)) {'Python.Python.3.14'}
    $frameworks=@(Get-AppxPackage -PackageTypeFilter Framework -ErrorAction Stop | Where-Object { $_.Architecture -eq 'X64' -and $_.Status -eq 'Ok' })
    $required=@(
        @('Microsoft.VCLibs.140.00.UWPDesktop','14.0.33728.0','Microsoft.VCLibs.Desktop.14'),
        @('Microsoft.WindowsAppRuntime.2','2.0.1.0','Microsoft.WindowsAppRuntime.2')
    )
    if ($needsDotNet) {
        foreach ($row in $required) {
            if (!($frameworks | Where-Object { $_.Name -eq $row[0] -and [version]$_.Version -ge [version]$row[1] })) {$row[2]}
        }
    }
    if (!(Get-Service -Name AppXSvc -ErrorAction SilentlyContinue)) {Write-Warning 'AppX deployment is unavailable. Review Windows servicing.'}
    if (!(Test-AIRegistration 'Microsoft.WindowsStore')) {Write-Warning 'Microsoft Store is missing. Restore the Store in Windows for Gallery installation.'}
}
function Initialize-SetupTools([string[]]$Selected=@()) {
    if ($script:toolsReady -and $script:providersChecked) {return}
    if (@(Test-PrivacyGuard).Count) {
        $script:exitCode=1
        Write-Warning 'Managed device indicators detected. Prerequisite installation is skipped; ask your administrator to provide the required tools.'
        $script:toolsReady=$false;$script:providersChecked=$true
        return
    }
    Write-Host 'Checking tools for the selected components...' -ForegroundColor Cyan
    $missing=@(Get-SetupNeeds $Selected)
    if ($missing.Count) {
        Write-Host ('Missing: '+($missing -join ', '))
        Approve 'Install these requirements via WinGet for the selected components? No weights, apps or AI consent changes in this step.'
        foreach ($id in $missing) {
            try {
                if ($id -eq 'Microsoft.AppInstaller') {
                    Install-Module -Name Microsoft.WinGet.Client -RequiredVersion 1.30.320 -Scope CurrentUser -Repository PSGallery -ErrorAction Stop
                    Import-Module Microsoft.WinGet.Client -ErrorAction Stop
                    Repair-WinGetPackageManager -ErrorAction Stop
                } else { Install-WingetPackage $id }
            } catch {Write-Warning "$id failed: $($_.Exception.Message)"}
        }
        $missing=@(Get-SetupNeeds $Selected)
    }
    if (!$Selected.Count -or @($Selected | Where-Object { $_ -in 'Phi3','Phi4','Media' }).Count) {
        try { Initialize-WinMLProviders } catch { Write-Warning "Windows ML provider check: $($_.Exception.Message)" }
    } else { $script:providersChecked=$true }
    $script:toolsReady=!$missing.Count
    if ($missing.Count) { $script:exitCode=1; Write-Warning "Still missing: $($missing -join ', '). Other components remain selectable." }
    else {Write-Host 'Shared tools ready. Frameworks bundled by apps are resolved by their installer.' -ForegroundColor Green}
}
function Test-OptionalTool([string]$Name) {
    switch ($Name) {
        PowerToys {
            foreach ($dir in $env:LOCALAPPDATA,$env:ProgramFiles,"$env:LOCALAPPDATA\Programs") {
                $exe=Join-Path $dir 'PowerToys\PowerToys.exe'
                if (Test-Path -LiteralPath $exe) {
                    $sig=Get-AuthenticodeSignature -LiteralPath $exe
                    if ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match 'CN=Microsoft Corporation') {return $true}
                }
            }
            return $false
        }
        Copilot {return (Test-AIRegistration 'Microsoft.Copilot')}
        AIDevGallery {return [bool](Get-AppxPackage -Name Microsoft.AIDevGallery -ErrorAction Stop | Where-Object { $_.PackageFamilyName -eq 'Microsoft.AIDevGallery_8wekyb3d8bbwe' -and $_.Status -eq 'Ok' })}
        FoundryJS {return (Test-FoundryProject)}
        FoundryLocal {
            # A package or Python SDK is not proof of a functioning CLI.
            $exe=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Microsoft/WindowsApps/foundry.exe'
            if (!(Test-Path -LiteralPath $exe -PathType Leaf)) {return $false}
            if (!$exe) {return $false}
            $out=& $exe --version 2>$null
            return ($LASTEXITCODE -eq 0 -and [string]$out -match '\d+\.\d+')
        }
        default {throw 'Unknown optional tool.'}
    }
}
function Install-OptionalTool([string]$Name) {
    if (Test-OptionalTool $Name) {Write-Host "$Name already installed.";return}
    switch ($Name) {
        PowerToys {Install-WingetPackage 'Microsoft.PowerToys'}
        FoundryJS {Install-FoundryProject}
        FoundryLocal {Install-WingetPackage 'Microsoft.FoundryLocal'}
        Copilot {Install-StoreProduct -Id (Get-AIStoreApps)['Microsoft.Copilot'] -Name 'Microsoft.Copilot'}
        AIDevGallery {Install-StoreProduct -Id '9N9PN1MM3BD5' -Name 'Microsoft.AIDevGallery'}
        default {throw 'Unknown optional tool.'}
    }
    if (!(Test-OptionalTool $Name)) {throw "$Name registration not confirmed. Check the installer or sign in again."}
}
function Select-SetupItems {
    $names=@('PhiSilica','Phi3','Aion','Phi4','PowerToys','AIDevGallery','FoundryLocal','Media','Copilot','FoundryJS')
    Write-Host 'Select any combination by number. Only your selection will be set up.' -ForegroundColor Cyan
    Write-Host '  [x] 1 Phi Silica (Windows)   [x] 2 Phi-3 Mini    [x] 3 Aion'
    Write-Host '  [ ] 4 Phi-4 Mini (3.44 GB)  [ ] 5 PowerToys     [ ] 6 AI Dev Gallery'
    Write-Host '  [ ] 7 Foundry Local CLI     [ ] 8 Media'
    Write-Host '  [ ] 9 Microsoft Copilot     [ ] 10 Foundry JS SDK + OpenAI client (local project)'
    Write-Host 'PowerToys: Advanced Paste can use Windows AI or Foundry Local.'
    Write-Host 'Gallery: choose a compatible model inside a sample. No account or Visual Studio required to run the app.'
    Write-Host 'Provider apps are optional. Models for those providers are managed separately.'
    do {
        $typed=(Read-Host 'Enter = 1,2,3   /   e.g. 2,4,5,6   /   B = back').Trim()
        if ($typed -eq 'b') {return}
        if (!$typed) {$typed='1,2,3'}
    } until ($typed -match '^(10|[1-9])(\s*,\s*(10|[1-9]))*$')
    $typed.Split(',')|ForEach-Object { $names[[int]$_-1] }|Select-Object -Unique
}

function Start-Menu {
    do {
        Write-Host 'WINDOWS AI SETUP   /   DETECT  +  REPAIR  +  VERIFY' -ForegroundColor Cyan
        Write-Host '  Enter  Choose models and apps (default: Phi Silica, Phi-3 Mini, Aion)' -ForegroundColor Green
        Write-Host '  1   Check Windows settings and components'
        Write-Host '  2   Default models + media        3   Select components'
        Write-Host '  4   Test installed models       5   Model test window'
        Write-Host '  6   Speech and images           7   Windows Update'
        Write-Host '  8   Preview channels            9   Windows OCR'
        Write-Host '  R   Restore Microsoft Copilot and Microsoft 365 Copilot from Store'
        Write-Host '  T   Native text tools'
        Write-Host '  S   Windows AI settings         Q   Quit'
        $pick=Read-Host 'Choose'
        if ($pick -eq 'q') { return }
        if ($pick -eq 't') {
            $op=Read-Host 'generate, summarize, rewrite, table, embed, prompt-length, structured, context, stream or Enter to return'
            if ($op -cnotin 'generate','summarize','rewrite','table','embed','prompt-length','structured','context','stream') { continue }
            $text=Read-Host 'Text'
            $jsonSchema=if ($op -eq 'structured') { Read-Host 'JSON schema' }
            $nextPrompt=if ($op -eq 'context') { Read-Host 'Follow-up' }
            try { Use-Native $op $text $jsonSchema $nextPrompt } catch { Write-Warning $_.Exception.Message }
            continue
        }
        if ($pick -eq 'r') {
            try { $Action='RestoreApps'; Start-Assistant } catch {Write-Warning $_.Exception.Message}
            continue
        }
        if ($pick -eq 's') { try { Show-WindowsSettings } catch { Write-Warning $_.Exception.Message };continue }
        if ($pick -notmatch '^[1-9]?$') { continue }
        $Action=@('Setup','Check','Full','Setup','Verify','Test','Media','Upgrade','Channels','OCR')[[int]$pick]
        $Models=@('PhiSilica','Phi3','Aion')
        $Backend='Auto'
        if ($pick -in '','3') {
            $Models=@(Select-SetupItems)
            if (!$Models.Count) {continue}
        }
        if ($pick -eq '5') {
            $n=Read-Host 'Select a test: 1 Phi Silica (default), 2 Phi-3 Mini, 3 Aion, 4 Phi-4 Mini'
            if ($n -notmatch '^[1234]?$') { continue }
            $Backend=@('Auto','Windows','Phi3','Aion','Phi4')[[int]$n]
        }
        try { Start-Assistant } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow }
    } while ($true)
}
if ($Action -eq 'MachineRepair') {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'Use the PowerShell 7 setup menu.' }
    $inventory=Get-AIInventory
    Show-WindowsAI $inventory
    Save-WindowsAIState $inventory
    Repair-WindowsAI $inventory -MachineOnly
    Show-WindowsAI (Get-AIInventory)
    return
}
if ($Action -eq 'Plan') { Show-Plan;return }
if ($Action -eq 'Check' -and $PSVersionTable.PSVersion.Major -lt 7) { Show-Plan; Write-Host 'For a full read-only check, use PowerShell 7.';return }
if ($Action -eq 'Check' -and $env:OS -ne 'Windows_NT') { Show-Checks; return }
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
if ($Action -in @('Upgrade','Channels')) { Start-Assistant; return }
if ($PSVersionTable.PSVersion -lt [version]'7.2') {
    $shell=Find-Executable @('pwsh.exe',"$env:ProgramFiles\PowerShell\7\pwsh.exe")
    if (!$shell) {
        Approve 'Install Microsoft PowerShell 7 using winget?'
        Install-WingetPackage 'Microsoft.PowerShell'
        $shell=Find-Executable @("$env:ProgramFiles\PowerShell\7\pwsh.exe",'pwsh.exe')
    }
    if (!$shell -or !$PSCommandPath) { throw 'Use the downloaded Start.ps1 in PowerShell 7.' }
    $pass=@('-NoLogo','-NoProfile','-File',$PSCommandPath)
    foreach($item in $PSBoundParameters.GetEnumerator()){
        if($item.Value -is [switch]){if($item.Value){$pass+="-"+$item.Key}}
        elseif ($item.Key -eq 'Models') { $pass+='-Components';$pass+=($item.Value -join ',') }
        else { $pass+="-"+$item.Key;$pass+=[string]$item.Value }
    }
    & $shell @pass
    if ($LASTEXITCODE) {throw 'PowerShell 7 returned a failure. See the component log above.'}
    return
}

if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'X64') { throw 'This build targets 64-bit Windows on Intel or AMD.' }
if ($Action -in @('Check','Settings','Apps')) { Start-Assistant; if ($script:exitCode) { exit $script:exitCode }; return }
$workspace=Join-Path $root ([guid]::NewGuid().ToString('N'))
$script:acceptedPreview=$false
$script:aionRelease='https://github.com/microsoft/Aion-Instruct-Preview-Sample/releases/download/v1.1.0.2'
[void][IO.Directory]::CreateDirectory($workspace)
[void][IO.Directory]::CreateDirectory($cache)
$previous=$env:PHI_SILICA_APP_CACHE
$env:PHI_SILICA_APP_CACHE=$cache
try { $lock=[IO.File]::Open((Join-Path $root 'in-use.lock'),'OpenOrCreate','ReadWrite','None') }
catch [IO.IOException] { throw 'A setup or verification is already running. Wait for the final summary before retrying.' }
try {
    Expand-Sources $workspace
    . "$workspace/tools/Install-Aion.ps1"
    . "$workspace/tools/Install-Media.ps1"
    if ($Action -eq 'Menu') { Start-Menu } else { Start-Assistant }
} finally {
    $env:PHI_SILICA_APP_CACHE=$previous
    $lock.Dispose()
    $full=[IO.Path]::GetFullPath($workspace)
    if ([IO.Path]::GetDirectoryName($full) -eq $root -and [IO.Path]::GetFileName($full) -match '^[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $full -Recurse -Force
    }
}
if ($script:exitCode) { exit $script:exitCode }

<#
# PolyForm Noncommercial License 1.0.0

<https://polyformproject.org/licenses/noncommercial/1.0.0>

## Acceptance

In order to get any license under these terms, you must agree to them as both strict obligations and conditions to all your licenses.

## Copyright License

The licensor grants you a copyright license for the software to do everything you might do with the software that would otherwise infringe the licensor's copyright in it for any permitted purpose.  However, you may only distribute the software according to [Distribution License](#distribution-license) and make changes or new works based on the software according to [Changes and New Works License](#changes-and-new-works-license).

## Distribution License

The licensor grants you an additional copyright license to distribute copies of the software.  Your license to distribute covers distributing the software with changes and new works permitted by [Changes and New Works License](#changes-and-new-works-license).

## Notices

You must ensure that anyone who gets a copy of any part of the software from you also gets a copy of these terms or the URL for them above, as well as copies of any plain-text lines beginning with `Required Notice:` that the licensor provided with the software.  For example:

> Required Notice: Copyright Yoyodyne, Inc. (http://example.com)

## Changes and New Works License

The licensor grants you an additional copyright license to make changes and new works based on the software for any permitted purpose.

## Patent License

The licensor grants you a patent license for the software that covers patent claims the licensor can license, or becomes able to license, that you would infringe by using the software.

## Noncommercial Purposes

Any noncommercial purpose is a permitted purpose.

## Personal Uses

Personal use for research, experiment, and testing for the benefit of public knowledge, personal study, private entertainment, hobby projects, amateur pursuits, or religious observance, without any anticipated commercial application, is use for a permitted purpose.

## Noncommercial Organizations

Use by any charitable organization, educational institution, public research organization, public safety or health organization, environmental protection organization, or government institution is use for a permitted purpose regardless of the source of funding or obligations resulting from the funding.

## Fair Use

You may have "fair use" rights for the software under the law. These terms do not limit them.

## No Other Rights

These terms do not allow you to sublicense or transfer any of your licenses to anyone else, or prevent the licensor from granting licenses to anyone else.  These terms do not imply any other licenses.

## Patent Defense

If you make any written claim that the software infringes or contributes to infringement of any patent, your patent license for the software granted under these terms ends immediately. If your company makes such a claim, your patent license ends immediately for work on behalf of your company.

## Violations

The first time you are notified in writing that you have violated any of these terms, or done anything with the software not covered by your licenses, your licenses can nonetheless continue if you come into full compliance with these terms, and take practical steps to correct past violations, within 32 days of receiving notice.  Otherwise, all your licenses end immediately.

## No Liability

***As far as the law allows, the software comes as is, without any warranty or condition, and the licensor will not be liable to you for any damages arising out of these terms or the use or nature of the software, under any kind of legal claim.***

## Definitions

The **licensor** is the individual or entity offering these terms, and the **software** is the software the licensor makes available under these terms.

**You** refers to the individual or entity agreeing to these terms.

**Your company** is any legal entity, sole proprietorship, or other kind of organization that you work for, plus all organizations that have control over, are under the control of, or are under common control with that organization.  **Control** means ownership of substantially all the assets of an entity, or the power to direct its management and policies by vote, contract, or otherwise.  Control can be direct or indirect.

**Your licenses** are all the licenses granted to you for the software under these terms.

**Use** means anything you do with the software requiring one of your licenses.

#>
