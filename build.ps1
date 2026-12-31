$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
    & "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 /out:Podkop-Ports.exe Ports.cs RaisedButton.cs
    if($LASTEXITCODE){throw 'Build failed'}
    $test=Start-Process ./Podkop-Ports.exe -ArgumentList '--self-test' -WindowStyle Hidden -PassThru -Wait
    if($test.ExitCode){throw 'Offline checks failed'}
    $lines=foreach($file in 'Podkop-Ports.exe','podkop-ports.sh'){"$((Get-FileHash $file).Hash.ToLowerInvariant())  $file"}
    ($lines -join "`n")+"`n" | Set-Content SHA256SUMS.txt -NoNewline -Encoding ascii
    $lines
}finally{Pop-Location}
