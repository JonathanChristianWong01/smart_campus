param([string]$Project='D:\smart_campus')
$ErrorActionPreference='Stop'
$Project=(Resolve-Path $Project).Path
foreach($name in @('pubspec.yaml','lib\services\offline_document_service.dart')){
 if(!(Test-Path (Join-Path $Project $name))){throw "Prasyarat paket AI offline lama belum ada: $name"}
}
# Get dependency source before copying files or touching the user's pubspec.
& (Join-Path $PSScriptRoot 'SIAPKAN_SUMBER_NATIVE.ps1')
$backup=Join-Path (Split-Path $Project -Parent) ('smart_campus_backups\MM_OFFLINE_'+(Get-Date -Format 'yyyyMMdd_HHmmss_fff'))
New-Item -ItemType Directory -Force $backup | Out-Null
$sourceFiles=@()
foreach($base in @('lib','test','plugins')){
 foreach($item in Get-ChildItem (Join-Path $PSScriptRoot $base) -File -Recurse){
  $relative=$item.FullName.Substring($PSScriptRoot.Length+1)
  $sourceFiles+=@{relative=$relative;source=$item.FullName}
 }
}
foreach($relative in (@('pubspec.yaml','pubspec.lock')+@($sourceFiles | ForEach-Object {$_.relative}))){
 $file=Join-Path $Project $relative
 if(Test-Path $file){
  $dest=Join-Path $backup $relative
  New-Item -ItemType Directory -Force (Split-Path $dest -Parent) | Out-Null
  Copy-Item $file $dest -Force
 }
}
foreach($item in $sourceFiles){
 $dest=Join-Path $Project $item.relative
 New-Item -ItemType Directory -Force (Split-Path $dest -Parent) | Out-Null
 Copy-Item $item.source $dest -Force
}
Write-Host "Backup: $backup"
Push-Location $Project
try{
 flutter pub add campus_vision --path plugins/campus_vision
 if($LASTEXITCODE -ne 0){throw 'Dependency campus_vision gagal.'}
 flutter pub add campus_speech --path plugins/campus_speech
 if($LASTEXITCODE -ne 0){throw 'Dependency campus_speech gagal.'}
 flutter pub add crypto
 if($LASTEXITCODE -ne 0){throw 'Dependency crypto gagal.'}
 dart format lib/screens/campus_ai_screen.dart lib/services/campus_multimodal_policy.dart lib/services/campus_multimodal_service.dart test/campus_multimodal_policy_test.dart
 if($LASTEXITCODE -ne 0){throw 'Format gagal.'}
 flutter analyze
 if($LASTEXITCODE -ne 0){throw 'Analyze belum bersih; kirim output. Jangan langsung build.'}
 flutter test
 if($LASTEXITCODE -ne 0){throw 'Test gagal; kirim output.'}
 Write-Host 'Sumber terpasang. Jalankan flutter run untuk menguji build native. Belum termasuk model.'
}finally{Pop-Location}
