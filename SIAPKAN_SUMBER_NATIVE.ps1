$ErrorActionPreference='Stop'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
$items=Get-Content (Join-Path $PSScriptRoot 'native_sources.json') -Raw | ConvertFrom-Json
$tempRoot=Join-Path $PSScriptRoot '_unduhan_native'
New-Item -ItemType Directory -Force $tempRoot | Out-Null
foreach($item in $items){
 $plugin=if($item.folder -eq 'llama'){'campus_vision'}else{'campus_speech'}
 $target=Join-Path $PSScriptRoot "plugins\$plugin\android\src\main\cpp\$($item.folder)"
 $stamp=Join-Path $target 'CAMPUS_SOURCE_COMMIT.txt'
 if((Test-Path $stamp) -and ([IO.File]::ReadAllText($stamp).Trim() -eq $item.commit)){Write-Host "Sumber sudah tersedia: $($item.repo)";continue}
 if(Test-Path $target){throw "Target sudah ada tanpa stamp cocok: $target. Jangan menimpa modifikasi; pindahkan folder itu dahulu."}
 $zip=Join-Path $tempRoot "$($item.folder).zip"
 & curl.exe --fail --location --retry 3 --output $zip $item.url
 if($LASTEXITCODE -ne 0){throw 'Unduhan sumber native gagal.'}
 if((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -ne $item.sha256){throw 'Hash sumber native tidak cocok. Berhenti, jangan bypass verifikasi.'}
 # Windows tar handles this archive without PowerShell expanding millions of byte objects.
 & tar.exe -xf $zip -C $tempRoot
 if($LASTEXITCODE -ne 0){throw 'Ekstraksi gagal. Gunakan folder paket dengan path pendek, misalnya D:\AI_MM.'}
 $expanded=Join-Path $tempRoot "$($item.repo)-$($item.commit)"
 if(!(Test-Path $expanded)){throw 'Folder hasil ekstraksi tidak ditemukan.'}
 Move-Item $expanded $target
 [IO.File]::WriteAllText($stamp,$item.commit)
}
Write-Host 'Sumber llama.cpp/mtmd dan whisper.cpp siap. Pemberitahuan lisensi ikut di folder sumber; jangan dihapus.'
