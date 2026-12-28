param([string]$Root)
$ErrorActionPreference='Stop'
Add-Type -Path "$PSHOME/Microsoft.CodeAnalysis.dll"
Add-Type -Path "$PSHOME/Microsoft.CodeAnalysis.CSharp.dll"
[Microsoft.CodeAnalysis.SyntaxTree[]]$trees=foreach($p in "$PSScriptRoot/Phi.cs","$Root/Payload.cs"){
 [Microsoft.CodeAnalysis.CSharp.CSharpSyntaxTree]::ParseText([IO.File]::ReadAllText($p),$null,[IO.Path]::GetFileName($p))
}
[Microsoft.CodeAnalysis.MetadataReference[]]$refs=foreach($n in 'mscorlib','System','System.Core','System.Web.Extensions','System.Windows.Forms','System.Drawing','System.IO.Compression','System.IO.Compression.FileSystem'){
 [Microsoft.CodeAnalysis.MetadataReference]::CreateFromFile("$Root/$n.dll")
}
$opts=[Microsoft.CodeAnalysis.CSharp.CSharpCompilationOptions]::new([Microsoft.CodeAnalysis.OutputKind]::WindowsApplication).WithPlatform([Microsoft.CodeAnalysis.Platform]::X64).WithOptimizationLevel([Microsoft.CodeAnalysis.OptimizationLevel]::Release).WithDeterministic($true)
$c=[Microsoft.CodeAnalysis.CSharp.CSharpCompilation]::Create('PhiSilicaRTX',$trees,$refs,$opts)
$r=$c.CreateDefaultWin32Resources($true,$false,$null,$null)
$o=[IO.File]::Create("$Root/Phi Silica RTX.exe")
try { $res=$c.Emit($o,$null,$null,$r); if(!$res.Success){$res.Diagnostics | ForEach-Object { $_.ToString() };throw 'compile failed'} } finally {$o.Dispose();$r.Dispose()}
