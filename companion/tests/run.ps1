$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $compiler)) {
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
$testExe = Join-Path $env:TEMP ('swm-competition-tests-' + [guid]::NewGuid().ToString('N') + '.exe')
& $compiler /nologo /target:exe /main:Test "/out:$testExe" /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Core.dll /r:System.Web.Extensions.dll (Join-Path $PSScriptRoot '..\src\Companion.cs') (Join-Path $PSScriptRoot 'CompetitionTests.cs') (Join-Path $PSScriptRoot 'MemoryTests.cs')
if ($LASTEXITCODE -ne 0) { throw 'Competition tests did not compile' }
& $testExe
if ($LASTEXITCODE -ne 0) { throw 'Competition tests failed' }
