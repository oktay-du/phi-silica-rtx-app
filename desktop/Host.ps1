$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$PSStyle.OutputRendering='PlainText'
[Console]::InputEncoding=[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$payload = [Console]::In.ReadToEnd() | ConvertFrom-Json -AsHashtable
if ($payload.ContainsKey('Gui') -and $payload.Gui) {
    $payload.Remove('Gui')
    function Read-Host([string]$Prompt) {
        Add-Type -AssemblyName System.Windows.Forms
        if ($Prompt -match 'preview license') {
            $Prompt += "`nThis preview is restricted to development and testing. Choose Yes to accept the Microsoft terms or No to cancel."
            $Prompt += "`nhttps://github.com/microsoft/Aion-Instruct-Preview-Sample/blob/main/docs/Aion-Instruct-Preview-Pre-Release-EULA.docx"
        }
        $reply=[System.Windows.Forms.MessageBox]::Show($Prompt,'Phi Silica RTX · Approval','YesNo','Question','Button2')
        if ($reply -ne 'Yes') { return 'n' }
        if ($Prompt -match 'Type RESTORE') { return 'RESTORE' }
        if ($Prompt -match 'Type REPAIR') { return 'REPAIR' }
        return 'y'
    }
}
& "$PSScriptRoot/Start.ps1" @payload
