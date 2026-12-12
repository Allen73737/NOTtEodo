# Rebuilds docs/NOTtEodo-User-Manual.pdf from NOTtEodo-User-Manual.html with headless Chrome.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$html = Join-Path $here 'NOTtEodo-User-Manual.html'
$pdf = Join-Path (Split-Path -Parent $here) 'NOTtEodo-User-Manual.pdf'
$chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$profileDir = Join-Path $env:TEMP 'notteodo-manual-pdf'
& $chrome --headless=new --disable-gpu --no-pdf-header-footer --user-data-dir="$profileDir" --print-to-pdf="$pdf" ("file:///" + ($html -replace '\\', '/')) | Out-Null
Start-Sleep -Seconds 2
Get-Item $pdf | Select-Object FullName, Length, LastWriteTime
